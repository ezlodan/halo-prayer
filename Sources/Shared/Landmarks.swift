import SwiftUI

/// Draws one landmark in its own coordinates: `dx` across from its middle, heights up from the
/// ground, in points. Everything is a flat silhouette a few dozen points tall.
struct Sketch {
    typealias P = (CGFloat, CGFloat)
    var d = SkylineDrawing()
    var rng: SeededRandom
    let x, g: CGFloat

    private func at(_ p: P) -> CGPoint { CGPoint(x: x + p.0, y: g - p.1) }

    /// Joins a part on. A true union, so parts that cross never knock holes in each other.
    private mutating func add(_ p: Path) { d.path = d.path.isEmpty ? p : d.path.union(p) }

    /// `lit`: windows may light up in it at night.
    mutating func box(_ dx: CGFloat, _ w: CGFloat, _ h: CGFloat, from h0: CGFloat = 0, lit: Bool = false) {
        let r = CGRect(x: x + dx - w / 2, y: g - h, width: w, height: h - h0 + (h0 == 0 ? 2 : 0.3))
        add(Path(r))
        if lit { d.bodies.append(r) }
    }
    mutating func poly(_ pts: [P]) {
        var p = Path()
        p.addLines(pts.map(at)); p.closeSubpath()
        add(p)
    }
    mutating func taper(_ dx: CGFloat, _ w0: CGFloat, _ w1: CGFloat, _ h0: CGFloat, _ h1: CGFloat, lit: Bool = false) {
        let b = h0 == 0 ? -1 : h0 - 0.3
        poly([(dx - w0 / 2, b), (dx - w1 / 2, h1), (dx + w1 / 2, h1), (dx + w0 / 2, b)])
        if lit { let w = min(w0, w1); d.bodies.append(CGRect(x: x + dx - w / 2, y: g - h1, width: w, height: h1 - h0)) }
    }
    mutating func tri(_ dx: CGFloat, _ w: CGFloat, _ h0: CGFloat, _ h1: CGFloat) { taper(dx, w, 0.3, h0, h1) }
    /// A soft ridge line through these points, easing down into the ground at both ends.
    mutating func ridge(_ pts: [P]) {
        var p = Path()
        p.move(to: at(pts[0]))
        for i in 0..<pts.count - 1 {
            let a = pts[max(0, i - 1)], b = pts[i], c = pts[i + 1], e = pts[min(pts.count - 1, i + 2)]
            let k: CGFloat = 0.19
            p.addCurve(to: at(c), control1: at((b.0 + (c.0 - a.0) * k, b.1 + (c.1 - a.1) * k)),
                       control2: at((c.0 - (e.0 - b.0) * k, c.1 - (e.1 - b.1) * k)))
        }
        p.closeSubpath()
        add(p)
    }
    mutating func spire(_ dx: CGFloat, _ h0: CGFloat, _ h1: CGFloat, w: CGFloat = 0.7) { box(dx, w, h1, from: h0 - 0.3) }
    mutating func oval(_ dx: CGFloat, _ h: CGFloat, _ w: CGFloat, _ tall: CGFloat) {
        add(Path(ellipseIn: CGRect(x: x + dx - w / 2, y: g - h - tall / 2, width: w, height: tall)))
    }
    /// Half an ellipse sitting at `h`.
    mutating func dome(_ dx: CGFloat, _ r: CGFloat, at h: CGFloat, tall: CGFloat = 1) {
        let k: CGFloat = 0.5523, t = r * tall
        var p = Path()
        p.move(to: at((dx - r, h - 0.4)))
        p.addCurve(to: at((dx, h + t)), control1: at((dx - r, h + t * k)), control2: at((dx - r * k, h + t)))
        p.addCurve(to: at((dx + r, h - 0.4)), control1: at((dx + r * k, h + t)), control2: at((dx + r, h + t * k)))
        p.closeSubpath()
        add(p)
    }
    mutating func onion(_ dx: CGFloat, _ r: CGFloat, at h: CGFloat) {
        var p = Path()
        Skyline.onion(&p, cx: x + dx, base: g - h, r: r)
        add(p)
    }
    mutating func stroke(_ pts: [P], _ w: CGFloat = 0.8) {
        var p = Path()
        p.addLines(pts.map(at))
        add(p.strokedPath(StrokeStyle(lineWidth: w, lineJoin: .round)))
    }
    mutating func arc(_ a: P, _ c: P, _ b: P, _ w: CGFloat = 0.8) {
        var p = Path()
        p.move(to: at(a)); p.addQuadCurve(to: at(b), control: at(c))
        add(p.strokedPath(StrokeStyle(lineWidth: w)))
    }
    /// A filled shape made of curves: each step is a control point and an end point.
    mutating func shape(_ start: P, _ steps: [(P, P)]) {
        var p = Path()
        p.move(to: at(start))
        for s in steps { p.addQuadCurve(to: at(s.1), control: at(s.0)) }
        p.closeSubpath()
        add(p)
    }
    /// An arched opening cut right through what is drawn so far.
    mutating func hole(_ dx: CGFloat, _ w: CGFloat, _ h: CGFloat, from h0: CGFloat = -3) {
        let r = min(w / 2, h - h0)
        var p = Path()
        p.addRect(CGRect(x: x + dx - w / 2, y: g - h + r, width: w, height: max(0, h - h0 - r)))
        p.addEllipse(in: CGRect(x: x + dx - w / 2, y: g - h, width: w, height: r * 2))
        d.path = d.path.subtracting(p)
    }
    mutating func gap(_ pts: [P]) {
        var p = Path()
        p.addLines(pts.map(at)); p.closeSubpath()
        d.path = d.path.subtracting(p)
    }
    mutating func eye(_ dx: CGFloat, _ h: CGFloat, _ w: CGFloat, _ tall: CGFloat) {
        d.path = d.path.subtracting(Path(ellipseIn: CGRect(x: x + dx - w / 2, y: g - h - tall / 2, width: w, height: tall)))
    }
    mutating func columns(_ dx: CGFloat, _ count: Int, across w: CGFloat, _ cw: CGFloat, _ h0: CGFloat, _ h1: CGFloat) {
        for i in 0..<count { box(dx - w / 2 + cw / 2 + (w - cw) * CGFloat(i) / CGFloat(count - 1), cw, h1, from: h0) }
    }
    /// A round minaret with a balcony and a pointed cap.
    mutating func minaret(_ dx: CGFloat, _ h: CGFloat, _ w: CGFloat = 2) {
        box(dx, w, h * 0.82); box(dx, w * 1.8, h * 0.64, from: h * 0.61)
        tri(dx, w * 1.3, h * 0.82, h)
    }
    mutating func wheel(_ r: CGFloat, spokes: Int = 8, _ dx: CGFloat = 0) {
        let h = r + 3
        let c = CGRect(x: x + dx - r, y: g - h - r, width: r * 2, height: r * 2)
        add(Path(ellipseIn: c).strokedPath(StrokeStyle(lineWidth: 1.2)))
        for i in 0..<spokes {
            let a = CGFloat(i) * .pi / CGFloat(spokes)
            stroke([(dx - cos(a) * r, h - sin(a) * r), (dx + cos(a) * r, h + sin(a) * r)], 0.3)
        }
        for i in 0..<spokes * 2 {
            let a = CGFloat(i) * .pi / CGFloat(spokes)
            oval(dx + cos(a) * (r + 1), h + sin(a) * (r + 1), 1.7, 1.7)
        }
        stroke([(dx - r * 0.5, 0), (dx, h), (dx + r * 0.5, 0)], 1.2)
        oval(dx, h, 2.6, 2.6)
    }
    mutating func palm(_ dx: CGFloat, _ h: CGFloat) {
        arc((dx, -1), (dx + 1, h * 0.5), (dx + 0.4, h), 1)
        for (a, b) in [(-6, -3), (-5, 1.5), (-2, 3.5), (3, 3.5), (6, 1.5), (6.5, -3)] as [P] {
            arc((dx + 0.4, h), (dx + 0.4 + a * 0.6, h + b + 2.4), (dx + 0.4 + a, h + b - 1), 1.1)
        }
    }
    /// A suspension bridge: two towers, the deck, and the long dip of the cable.
    mutating func suspension(_ half: CGFloat, tower: CGFloat, deck: CGFloat, side: CGFloat, w: CGFloat = 2.4) {
        box(0, (half + side) * 2, deck, from: deck - 1.5)
        for s in [-1, 1] as [CGFloat] {
            box(s * half, w, tower)
            arc((s * half, tower), (s * (half + side * 0.45), deck + 2), (s * (half + side), deck), 0.7)
        }
        arc((-half, tower), (0, 2 * (deck + 2) - tower), (half, tower), 0.7)
        for i in 1..<9 {
            let u = CGFloat(i) / 9, y = (1 - 2 * u) * (1 - 2 * u)
            spire(half * (2 * u - 1), deck, deck + 2 + (tower - deck - 2) * y, w: 0.3)
        }
    }
    /// One mast with its cables fanned down to the deck.
    mutating func stays(_ dx: CGFloat, mast: CGFloat, deck: CGFloat, reach: CGFloat) {
        stroke([(dx - 3, -1), (dx, mast * 0.6), (dx + 3, -1)], 1.2)
        taper(dx, 1.8, 0.9, mast * 0.58, mast)
        box(dx, reach * 2, deck, from: deck - 1.4)
        for i in 1...5 {
            let u = CGFloat(i) / 5
            stroke([(dx - reach * u, deck), (dx, mast * (0.62 + 0.34 * u)), (dx + reach * u, deck)], 0.35)
        }
    }
    /// A hipped roof whose eaves turn up at the ends.
    mutating func eaves(_ dx: CGFloat, _ w: CGFloat, _ h0: CGFloat, _ h1: CGFloat, top: CGFloat) {
        shape((dx - w / 2, h0 + 1), [((dx - w * 0.28, h0 + (h1 - h0) * 0.25), (dx - top / 2, h1)), ((dx, h1), (dx + top / 2, h1)),
                                     ((dx + w * 0.28, h0 + (h1 - h0) * 0.25), (dx + w / 2, h0 + 1)), ((dx, h0 - 1), (dx - w / 2, h0 + 1))])
    }
    /// Steep gabled houses shoulder to shoulder.
    mutating func gables(_ dx: CGFloat, _ heights: [CGFloat], _ w: CGFloat = 6.4) {
        for (i, h) in heights.enumerated() {
            let c = dx + (CGFloat(i) - CGFloat(heights.count - 1) / 2) * w
            box(c, w - 0.7, h, lit: true)
            box(c, w + 0.2, min(6, h))
            if i.isMultiple(of: 2) { box(c, w * 0.62, h + 2, from: h); box(c, w * 0.3, h + 4, from: h + 2) }
            else { tri(c, w - 0.7, h, h + 5) }
        }
    }
}

/// A landmark, where along the skyline it stands, how much room it takes to each side, and how
/// tall the ordinary buildings beside it may be without hiding its shape.
struct Sight {
    let at, half, skirt: CGFloat
    let draw: (inout Sketch) -> Void
    /// Scenery that the city stands in front of.
    var isBehind = false
    /// A mountain right behind the city rather than far off.
    var isClose = false
    /// A mountain's snowline, in pt above the ground.
    var snowline: CGFloat? = nil
    /// Trees: the houses carry on among them.
    var isGreen = false
    /// A bridge, and how far the water under it reaches to each side.
    var water: CGFloat? = nil
    /// A wall or podium joining its parts at the street, this high.
    var podium: CGFloat = 0
    func joined(_ h: CGFloat = 5) -> Sight { var s = self; s.podium = h; return s }
    func over(_ water: CGFloat) -> Sight { var s = self; s.water = water; return s }
    func amongHouses() -> Sight { var s = self; s.isGreen = true; return s }
    init(_ at: CGFloat, _ half: CGFloat, skirt: CGFloat = 0, _ draw: @escaping (inout Sketch) -> Void) {
        self.at = at; self.half = half; self.skirt = skirt; self.draw = draw
    }

    /// A plain tower, for the real but less famous ones that give a skyline its outline.
    static func tower(_ at: CGFloat, _ w: CGFloat, _ h: CGFloat, spire: CGFloat = 0, slant: CGFloat = 0) -> Sight {
        Sight(at, w / 2 + 1, skirt: h * 0.5) { s in
            s.box(0, w, h, lit: true)
            if slant != 0 { s.poly([(-w / 2, h - 0.5), (slant > 0 ? w / 2 : -w / 2, h + abs(slant)), (w / 2, h - 0.5)]) }
            if spire > 0 { s.spire(0, h, h + spire) }
        }
    }
    static func stepped(_ at: CGFloat, _ steps: [(CGFloat, CGFloat)], spire: CGFloat = 0) -> Sight {
        Sight(at, (steps.first?.0 ?? 8) / 2 + 1, skirt: 12) { s in
            for (w, h) in steps { s.box(0, w, h, lit: true) }
            if let top = steps.last, spire > 0 { s.tri(0, min(2, top.0), top.1, top.1 + spire) }
        }
    }
    static func wheel(_ at: CGFloat, _ r: CGFloat) -> Sight { Sight(at, r + 3) { $0.wheel(r) } }
    static func palms(_ at: CGFloat, _ hs: [CGFloat] = [17, 22, 15]) -> Sight {
        Sight(at, CGFloat(hs.count) * 5 + 3) { s in
            for (i, h) in hs.enumerated() { s.palm((CGFloat(i) - CGFloat(hs.count - 1) / 2) * 9.5, h) }
        }.amongHouses()
    }
    static func suspension(_ at: CGFloat, _ half: CGFloat, tower: CGFloat, deck: CGFloat = 8, side: CGFloat = 14) -> Sight {
        Sight(at, half + side) { $0.suspension(half, tower: tower, deck: deck, side: side) }.over(half + side * 0.4)
    }
    static func stays(_ at: CGFloat, mast: CGFloat, reach: CGFloat) -> Sight {
        Sight(at, reach + 1) { $0.stays(0, mast: mast, deck: 6, reach: reach) }.over(reach * 0.75)
    }
    static func houses(_ at: CGFloat, _ hs: [CGFloat]) -> Sight {
        Sight(at, CGFloat(hs.count) * 3.2 + 1) { $0.gables(0, hs) }
    }
    /// Hills stand behind the city, in the haze. `close`: right behind the city, so a shade
    /// darker than a far range. `snow`: the height (pt) above which the peaks are white.
    static func mountain(_ at: CGFloat, close: Bool = false, snow: CGFloat? = nil, _ pts: [Sketch.P]) -> Sight {
        var s = Sight(at, pts.map { abs($0.0) }.max() ?? 20) { $0.ridge(pts) }
        s.isBehind = true
        s.isClose = close
        s.snowline = snow
        return s
    }
    /// A great mosque: hall, main dome with smaller ones beside it, and minarets.
    static func mosque(_ at: CGFloat, hall: CGFloat = 34, dome r: CGFloat = 7.5, minarets: [CGFloat] = [-21, 21], _ mh: CGFloat = 34,
                       onion: Bool = false) -> Sight {
        Sight(at, (minarets.map(abs).max() ?? 0) + 3) { s in
            s.box(0, hall, 9); s.box(0, r * 2 + 3, 12); s.box(0, r * 1.8, 15)
            if onion { s.onion(0, r, at: 15) } else { s.dome(0, r, at: 15, tall: 1.1) }
            let tip = 15 + r * (onion ? 1.3 : 1.1)
            s.spire(0, tip, tip + 4)
            for dx in [-hall * 0.36, hall * 0.36] { s.dome(dx, r * 0.45, at: 9, tall: 1.1) }
            for dx in minarets { s.minaret(dx, mh) }
        }.joined()
    }

    // MARK: North America

    static func liberty(_ at: CGFloat) -> Sight { Sight(at, 8) { s in
        s.box(0, 14, 4); s.box(0, 8, 9); s.taper(0, 6, 5, 9, 14)
        s.taper(0, 5.4, 3, 14, 26); s.oval(-0.2, 27.6, 2.8, 3.4)
        for a in [-2.6, -1.4, 0, 1.4, 2.4] as [CGFloat] { s.stroke([(-0.2, 28.4), (-0.2 + a, 31)], 0.4) }
        s.stroke([(1, 24.5), (3.2, 33)], 1.5); s.oval(3.4, 34.4, 2.2, 3)
    } }
    static func obelisk(_ at: CGFloat, _ h: CGFloat = 48, _ w: CGFloat = 5) -> Sight { Sight(at, 12) { s in
        s.taper(0, w, w * 0.68, 0, h); s.tri(0, w * 0.68, h, h + w * 0.8)
    } }
    static func capitol(_ at: CGFloat) -> Sight { Sight(at, 30) { s in
        s.box(0, 56, 7); s.box(0, 20, 10); s.box(-22, 11, 9); s.box(22, 11, 9)
        s.box(0, 14, 13); s.columns(0, 7, across: 12.4, 1.1, 13, 18); s.box(0, 13.4, 19.2, from: 18)
        s.dome(0, 6, at: 19, tall: 1.25); s.box(0, 2.6, 29, from: 26); s.spire(0, 29, 32.5, w: 1)
    } }
    static func lincoln(_ at: CGFloat) -> Sight { Sight(at, 18) { s in
        s.box(0, 34, 2.4); s.columns(0, 9, across: 28, 1.6, 2, 10.5); s.box(0, 30, 13, from: 10.5); s.box(0, 22, 15.5, from: 13)
    } }
    static func usBank(_ at: CGFloat) -> Sight { Sight(at, 8, skirt: 18) { s in
        s.box(0, 13, 30, lit: true); s.box(0, 10.5, 38, lit: true); s.box(0, 8, 42); s.columns(0, 4, across: 8, 1.2, 42, 44)
    } }
    static func laCityHall(_ at: CGFloat) -> Sight { Sight(at, 12) { s in
        s.box(0, 22, 11, lit: true); s.box(0, 8, 26, lit: true); s.taper(0, 7, 2.4, 26, 33); s.spire(0, 33, 36)
    } }
    static func observatory(_ at: CGFloat) -> Sight { Sight(at, 20) { s in
        s.box(0, 36, 6); s.box(0, 14, 10); s.dome(0, 6, at: 10); s.dome(-15, 3.6, at: 6); s.dome(15, 3.6, at: 6)
    } }
    static func goldenGate(_ at: CGFloat) -> Sight { Sight(at, 40) { s in
        s.suspension(20, tower: 40, deck: 9, side: 20, w: 3.4)
        for x in [-20, 20] as [CGFloat] { for h in [14, 21, 28, 34] as [CGFloat] { s.gap([(x - 0.7, h), (x + 0.7, h), (x + 0.7, h + 4), (x - 0.7, h + 4)]) } }
    }.over(27) }
    static func customHouse(_ at: CGFloat) -> Sight { Sight(at, 8) { s in
        s.box(0, 14, 9); s.box(0, 7.6, 29, lit: true); s.tri(0, 8.6, 29, 39)
    } }
    static func phillyHall(_ at: CGFloat) -> Sight { Sight(at, 19) { s in
        s.box(0, 34, 12, lit: true); s.taper(-13, 8, 5, 12, 17); s.taper(13, 8, 5, 12, 17)
        s.box(0, 8, 28); s.taper(0, 9, 6, 28, 34); s.dome(0, 3, at: 34, tall: 1.4); s.spire(0, 38, 44, w: 1.5)
    } }
    static func gabled(_ at: CGFloat) -> Sight { Sight(at, 10) { s in
        for (x, h) in [(-6, 20), (0, 29), (6, 38)] as [Sketch.P] { s.box(x, 6, h, lit: true); s.tri(x, 6, h, h + 5) }
    } }
    static func reunion(_ at: CGFloat) -> Sight { Sight(at, 8) { s in
        for x in [-2.4, 0, 2.4] as [CGFloat] { s.box(x, 1.1, 30) }
        s.oval(0, 35, 12, 12); s.spire(0, 41, 44)
    }.joined() }
    static func faceted(_ at: CGFloat) -> Sight { Sight(at, 8, skirt: 12) { s in
        s.poly([(-7, -1), (-7, 24), (-1, 42), (7, 30), (7, -1)]); s.d.bodies.append(CGRect(x: s.x - 6, y: s.g - 24, width: 12, height: 24))
    } }
    static func crowned(_ at: CGFloat, _ w: CGFloat = 10, _ h: CGFloat = 38, _ tip: CGFloat = 52) -> Sight { Sight(at, w / 2 + 2, skirt: 16) { s in
        s.box(0, w, h, lit: true); s.tri(0, w * 0.9, h, h + (tip - h) * 0.7); s.spire(0, h, tip)
    } }
    static func renCen(_ at: CGFloat) -> Sight { Sight(at, 15) { s in
        s.box(0, 28, 5); for (x, h) in [(-10, 27), (10, 27), (-5.4, 29), (5.4, 29)] as [Sketch.P] { s.box(x, 6, h, lit: true) }
        s.box(0, 7.4, 42, lit: true); s.box(0, 8.6, 41, from: 38.6); s.spire(2, 42, 47)
    } }
    static func stratosphere(_ at: CGFloat) -> Sight { Sight(at, 8) { s in
        s.taper(0, 6, 2.6, 0, 38); s.poly([(-2, 37), (-6.4, 43), (-5, 46), (5, 46), (6.4, 43), (2, 37)]); s.spire(0, 46, 57, w: 1.2)
    } }
    static func glassPyramid(_ at: CGFloat) -> Sight { Sight(at, 19) { $0.tri(0, 36, 0, 23) } }
    static func olympicTower(_ at: CGFloat) -> Sight { Sight(at, 26) { s in
        s.dome(-9, 16, at: 0, tall: 0.6)
        s.shape((22, -1), [((14, 14), (-5, 38)), ((-8, 39), (-8, 36)), ((4, 22), (7, -1))])
        for x in [-20, -14, -8, -3] as [CGFloat] { s.stroke([(-6, 36), (x, 8)], 0.35) }
    } }
    static func oratory(_ at: CGFloat) -> Sight { Sight(at, 17) { s in
        s.poly([(-16, -1), (-12, 5), (12, 5), (16, -1)]); s.box(0, 22, 12); s.box(0, 13, 17); s.dome(0, 7, at: 17, tall: 1.3); s.box(0, 2, 28.5, from: 25.5)
    } }
    static func canadaPlace(_ at: CGFloat) -> Sight { Sight(at, 24) { s in
        s.box(0, 46, 4)
        for i in 0..<5 { let x = CGFloat(i) * 8.6 - 17.2; s.shape((x - 4.6, 3.6), [((x - 1.6, 9), (x, 20)), ((x + 1.6, 9), (x + 4.6, 3.6))]) }
    } }
    static func lookout(_ at: CGFloat) -> Sight { Sight(at, 7, skirt: 10) { s in
        s.box(0, 11, 24, lit: true); s.box(0, 3, 32); s.oval(0, 33, 11, 4); s.spire(0, 34, 43)
    } }
    static func parliamentHill(_ at: CGFloat) -> Sight { Sight(at, 27) { s in
        s.box(0, 50, 9, lit: true); for x in [-21, -11, 11, 21] as [CGFloat] { s.tri(x, 8, 9, 15) }
        s.box(0, 6.4, 31); s.tri(0, 7.4, 31, 43); s.hole(0, 2, 27, from: 22)
    } }
    static func victoryColumn(_ at: CGFloat) -> Sight { Sight(at, 9) { s in
        s.box(0, 15, 3); s.box(0, 9, 8); s.box(0, 3, 35); s.box(0, 4.6, 36.4, from: 35); s.oval(0, 39.4, 1.8, 5)
        s.shape((0, 39), [((-5, 40), (-5.4, 45)), ((-2, 42), (0, 41)), ((2, 42), (5.4, 45)), ((5, 40), (0, 39))])
    } }
    static func cathedralTwin(_ at: CGFloat) -> Sight { Sight(at, 19) { s in
        s.box(0, 34, 11); s.box(0, 11, 14); s.dome(0, 4.8, at: 14, tall: 1.2); s.spire(0, 19, 23)
        for x in [-13, 13] as [CGFloat] { s.box(x, 7, 20); s.dome(x, 3.2, at: 20, tall: 1.7); s.hole(x, 2.2, 18, from: 14) }
    } }

    // MARK: South America

    static func sugarloaf(_ at: CGFloat) -> Sight { Sight(at, 48) { s in
        s.shape((-2, -1), [((4, 38), (17, 40)), ((30, 40), (36, -1))])
        s.shape((-46, -1), [((-38, 18), (-25, 17)), ((-10, 17), (-2, -1))])
        s.arc((-25, 17), (-6, 22), (14, 40), 0.5); s.box(-7, 3, 25.6, from: 23.8); s.box(17, 5, 42, from: 39); s.box(-25, 4, 19, from: 16)
    } }
    static func aqueduct(_ at: CGFloat) -> Sight { Sight(at, 26) { s in
        s.box(0, 50, 15)
        for i in 0..<8 { let x = CGFloat(i) * 6.1 - 21.35; s.hole(x, 4, 6.4); s.hole(x, 4, 13, from: 8) }
    } }
    static func crossedStays(_ at: CGFloat) -> Sight { Sight(at, 26) { s in
        s.stroke([(-9, -1), (6, 40)], 2); s.stroke([(9, -1), (-6, 40)], 2); s.box(0, 50, 7, from: 5.4)
        for i in 1...5 { let u = CGFloat(i) / 5
            s.stroke([(-25 * u, 7), (-1 - 5 * u, 22 + 17 * u)], 0.35); s.stroke([(25 * u, 7), (1 + 5 * u, 22 + 17 * u)], 0.35) }
    }.over(20) }
    static func leaningMast(_ at: CGFloat) -> Sight { Sight(at, 24) { s in
        s.box(0, 46, 5, from: 3.4); s.poly([(4, 3), (-13, 30), (9, 3)])
        for i in 1...7 { s.stroke([(-13 + CGFloat(i), 30 - CGFloat(i) * 1.5), (22 - CGFloat(i) * 1.8, 5)], 0.35) }
    }.over(18) }

    // MARK: Europe

    static func notreDame(_ at: CGFloat) -> Sight { Sight(at, 26) { s in
        s.box(8, 34, 11); s.poly([(-6, 11), (-6, 17), (22, 17), (25, 11)])
        s.taper(11, 2.6, 0.4, 16, 33)
        for x in [-22, -9] as [CGFloat] { s.box(x, 7, 24) }
        s.box(-15.5, 18, 16); s.eye(-15.5, 12, 4, 4)
        for x in [-21.5, -15.5, -9.5] as [CGFloat] { s.hole(x, 2.6, 5.5) }
        for x in [-23.3, -20.7, -10.3, -7.7] as [CGFloat] { s.hole(x, 1.1, 21, from: 16.6) }
        for x in [0, 6, 12, 18] as [CGFloat] { s.hole(x, 1.6, 8.6, from: 3) }
    } }
    static func triumphalArch(_ at: CGFloat, _ w: CGFloat = 22, _ h: CGFloat = 21) -> Sight { Sight(at, w / 2 + 2) { s in
        s.box(0, w, h); s.box(0, w + 2, h * 0.8, from: h * 0.74); s.hole(0, w * 0.34, h * 0.6)
    } }
    static func sacreCoeur(_ at: CGFloat) -> Sight { Sight(at, 18) { s in
        s.poly([(-17, -1), (-11, 6), (11, 6), (17, -1)]); s.box(0, 22, 14)
        s.box(0, 8, 18); s.dome(0, 4.6, at: 18, tall: 2.1); s.box(0, 1.4, 30, from: 27)
        for x in [-8, 8] as [CGFloat] { s.box(x, 4.4, 16); s.dome(x, 2.5, at: 16, tall: 2) }
    } }
    static func towerBridge(_ at: CGFloat) -> Sight { Sight(at, 30) { s in
        s.box(0, 58, 7, from: 5.4); s.box(0, 22, 22, from: 20.4); s.box(0, 22, 18.4, from: 17.4)
        for k in [-1, 1] as [CGFloat] {
            s.box(k * 11, 7, 24); s.tri(k * 11, 6, 24, 32)
            for e in [-3, 3] as [CGFloat] { s.box(k * 11 + e, 1.3, 26); s.tri(k * 11 + e, 1.5, 26, 29) }
            s.box(k * 11, 10, 3); s.box(k * 28, 3, 11); s.arc((k * 13, 19), (k * 20, 8), (k * 28, 10), 0.8)
            s.hole(k * 11, 2.4, 11.4, from: 7.2)
        }
    }.over(23) }
    static func tvTower(_ at: CGFloat) -> Sight { Sight(at, 7) { s in
        s.taper(0, 5, 1.6, 0, 36); s.oval(0, 38, 8.4, 8.4); s.spire(0, 41, 49, w: 1.4); s.spire(0, 49, 58, w: 0.7)
    } }
    static func brandenburg(_ at: CGFloat) -> Sight { Sight(at, 20) { s in
        s.box(0, 36, 1.4); s.columns(0, 6, across: 26, 2.1, 1, 12); s.box(0, 28, 15.4, from: 12); s.box(0, 16, 17.4, from: 15)
        s.box(-16, 5, 7.5); s.box(16, 5, 7.5)
        s.shape((-4.6, 17), [((-4, 21), (-1.4, 20)), ((0, 25), (1, 21)), ((4, 22), (4.6, 17))])
    } }
    static func reichstag(_ at: CGFloat) -> Sight { Sight(at, 21) { s in
        s.box(0, 38, 9.5); for x in [-17, 17] as [CGFloat] { s.box(x, 5.4, 14) }
        s.box(0, 13, 11); s.tri(0, 13, 11, 14); s.dome(0, 5.6, at: 13, tall: 1.5); s.spire(0, 21, 23)
        for x in [-11.6, -8, 8, 11.6] as [CGFloat] { s.hole(x, 1.5, 7, from: 2) }
    } }
    static func colosseum(_ at: CGFloat) -> Sight { Sight(at, 24) { s in
        s.poly([(-22, -1), (-21, 20), (4, 20), (7, 15), (12, 14), (14, 11), (20.6, 11), (21, -1)])
        for i in 0..<9 { let x = CGFloat(i) * 4.5 - 18.2
            s.hole(x, 2.5, 4.6); s.hole(x, 2.4, 10, from: 6.2); if x < 8 { s.hole(x, 2.2, 14.6, from: 11.6) } }
    } }
    static func stPeters(_ at: CGFloat) -> Sight { Sight(at, 27) { s in
        s.box(0, 40, 10); s.box(0, 46, 2); s.columns(-22, 4, across: 9, 1, 0, 6); s.columns(22, 4, across: 9, 1, 0, 6)
        s.box(-22, 10, 7.4, from: 6); s.box(22, 10, 7.4, from: 6); s.box(0, 15, 15.6); s.dome(0, 7.4, at: 15.5, tall: 1.25)
        s.box(0, 2.4, 27.6, from: 24); s.spire(0, 27, 30.6); s.dome(-11, 2.8, at: 10, tall: 1.2); s.dome(11, 2.8, at: 10, tall: 1.2)
    } }
    static func leaningPair(_ at: CGFloat) -> Sight { Sight(at, 17) { s in
        s.poly([(-16, -1), (-8.5, -1), (-2, 27), (-9.5, 27)]); s.poly([(16, -1), (8.5, -1), (2, 27), (9.5, 27)])
    } }
    static func gateOfFive(_ at: CGFloat) -> Sight { Sight(at, 17) { s in
        s.box(0, 31, 12); s.box(0, 11, 15); s.tri(0, 10, 15, 18.4); s.hole(0, 4, 9.6); s.hole(-6, 3.4, 8.8); s.hole(6, 3.4, 8.8)
        s.hole(-12, 2.6, 6.4); s.hole(12, 2.6, 6.4)
    } }
    static func sagradaFamilia(_ at: CGFloat) -> Sight { Sight(at, 19) { s in
        s.box(0, 32, 10); s.poly([(-12, 10), (0, 20), (12, 10)])
        for (x, h) in [(-13.5, 30), (-9.6, 36), (9.6, 36), (13.5, 30), (-4.4, 40), (4.4, 40), (0, 49)] as [Sketch.P] {
            let w: CGFloat = x == 0 ? 5 : 3.2
            s.shape((x - w / 2, -1), [((x - w / 2, h * 0.7), (x, h)), ((x + w / 2, h * 0.7), (x + w / 2, -1))]); s.oval(x, h, 1.4, 1.4)
        }
        s.hole(0, 4, 7); s.hole(-6.4, 2.4, 5); s.hole(6.4, 2.4, 5)
    } }
    static func bullet(_ at: CGFloat, _ h: CGFloat = 34, _ w: CGFloat = 9, spire: CGFloat = 0) -> Sight { Sight(at, w / 2 + 2, skirt: 10) { s in
        s.box(0, w, h * 0.62, lit: true); s.dome(0, w / 2, at: h * 0.61, tall: h * 0.39 / (w / 2)); if spire > 0 { s.spire(0, h - 1, h + spire) }
    } }
    static func windmill(_ at: CGFloat) -> Sight { Sight(at, 14) { s in
        s.box(0, 13, 5); s.taper(0, 10, 6, 5, 18); s.dome(0, 3.4, at: 18); s.box(0, 14, 8, from: 7)
        for a in [0.5, 2.07, 3.64, 5.21] as [CGFloat] {
            let c = cos(a), n = sin(a)
            s.stroke([(0, 19), (c * 14, 19 + n * 14)], 0.8)
            s.poly([(c * 3, 19 + n * 3), (c * 13.6, 19 + n * 13.6), (c * 13.6 - n * 2.8, 19 + n * 13.6 + c * 2.8), (c * 3 - n * 2.8, 19 + n * 3 + c * 2.8)])
        }
    } }
    static func steeple(_ at: CGFloat, _ h: CGFloat = 40, nave: CGFloat = 18) -> Sight { Sight(at, nave / 2 + 6) { s in
        s.box(3, nave, 8); s.poly([(3 - nave / 2, 8), (3 - nave / 2 + 2, 14), (1 + nave / 2, 14), (3 + nave / 2, 8)])
        s.box(-nave / 2 + 1, 6, h * 0.55); s.box(-nave / 2 + 1, 4.2, h * 0.68); s.tri(-nave / 2 + 1, 4.6, h * 0.68, h)
    } }
    static func atomium(_ at: CGFloat) -> Sight { Sight(at, 19) { s in
        let c: [Sketch.P] = [(0, 6), (-13, 13), (13, 13), (-13, 29), (13, 29), (0, 21), (0, 37)]
        for (a, b) in [(0, 1), (0, 2), (1, 3), (2, 4), (3, 6), (4, 6), (0, 5), (5, 6), (5, 1), (5, 2), (5, 3), (5, 4)] { s.stroke([c[a], c[b]], 1) }
        for p in c { s.oval(p.0, p.1, 8, 8) }
        s.stroke([(-4, 4), (-8, -1)], 0.9); s.stroke([(4, 4), (8, -1)], 0.9)
    } }
    static func townHall(_ at: CGFloat, _ h: CGFloat = 43) -> Sight { Sight(at, 19) { s in
        s.box(0, 34, 10, lit: true); s.poly([(-17, 10), (-14, 16), (14, 16), (17, 10)]); s.box(0, 5.6, h * 0.6)
        for e in [-2.6, 2.6] as [CGFloat] { s.tri(e, 1.6, h * 0.6, h * 0.7) }
        s.box(0, 3.8, h * 0.72); s.tri(0, 3.8, h * 0.72, h)
    } }
    static func stephansdom(_ at: CGFloat) -> Sight { Sight(at, 18) { s in
        s.box(3, 28, 9); s.poly([(-11, 9), (-8, 21), (14, 21), (17, 9)]); s.tri(-11, 3, 9, 25)
        s.taper(-3, 7.4, 4, 0, 26); s.tri(-3, 5, 26, 46); for e in [-3, 3] as [CGFloat] { s.tri(-3 + e, 1.8, 18, 27) }
    } }
    static func karlskirche(_ at: CGFloat) -> Sight { Sight(at, 17) { s in
        s.box(0, 30, 8); s.box(0, 10, 13); s.dome(0, 5.6, at: 13, tall: 1.5); s.box(0, 1.8, 24.6, from: 21); s.tri(0, 10, 8, 11)
        for x in [-9, 9] as [CGFloat] { s.box(x, 2.6, 19); s.dome(x, 1.6, at: 19, tall: 1.4) }
    } }
    static func pragueCastle(_ at: CGFloat) -> Sight { Sight(at, 30) { s in
        s.poly([(-30, -1), (-24, 6), (24, 6), (30, -1)]); s.box(0, 48, 12, lit: true); s.box(1, 20, 18); s.poly([(-9, 18), (-7, 23), (9, 23), (11, 18)])
        for x in [-9, -4.6] as [CGFloat] { s.box(x, 3.4, 26); s.tri(x, 3.6, 26, 38) }
        s.box(4, 4.4, 31); s.dome(4, 2.4, at: 31, tall: 1.4); s.tri(4, 1.6, 34, 42)
    } }
    static func tynChurch(_ at: CGFloat) -> Sight { Sight(at, 11) { s in
        s.box(0, 19, 10); s.tri(0, 8, 10, 20)
        for x in [-6, 6] as [CGFloat] { s.box(x, 5.4, 22); s.tri(x, 4.6, 22, 37); for e in [-2.4, 2.4] as [CGFloat] { s.tri(x + e, 1.4, 22, 28) } }
    } }
    static func stoneBridge(_ at: CGFloat, tower: Bool = true) -> Sight { Sight(at, 25) { s in
        s.box(0, 48, 8); for i in 0..<5 { s.hole(CGFloat(i) * 9 - 18, 6.4, 5.6) }
        if tower { s.box(-21, 6, 20); s.tri(-21, 6.6, 20, 28) }
    }.over(20) }
    static func budapest(_ at: CGFloat) -> Sight { Sight(at, 32) { s in
        s.box(0, 60, 8, lit: true); s.poly([(-28, 8), (-26, 12), (26, 12), (28, 8)]); s.box(0, 15, 14); s.box(0, 11, 18)
        s.dome(0, 5.6, at: 18, tall: 1.5); s.tri(0, 2, 26, 37)
        for x in [-9, 9, -18, 18, -28, 28] as [CGFloat] { let h: CGFloat = abs(x) < 10 ? 18 : 12; s.box(x, 2.8, h); s.tri(x, 2.8, h, h + 8) }
    } }
    static func parthenon(_ at: CGFloat) -> Sight { Sight(at, 38) { s in
        s.poly([(-37, -1), (-30, 9), (-24, 14), (25, 15), (31, 8), (37, -1)])
        s.box(0, 36, 16.4, from: 13); s.columns(0, 9, across: 33, 1.9, 16, 25); s.box(0, 35, 27.4, from: 25); s.poly([(-17.5, 27), (0, 32.4), (17.5, 27)])
    } }
    static func belem(_ at: CGFloat) -> Sight { Sight(at, 14) { s in
        s.box(4, 20, 8); s.box(-4, 10, 24); s.box(-4, 12, 19, from: 16.6)
        for x in [-9, 1, 6, 13] as [CGFloat] { let h: CGFloat = x > 2 ? 10.5 : 26; s.box(x, 2.2, h); s.dome(x, 1.5, at: h, tall: 1.3) }
        s.hole(-4, 2, 13, from: 9)
    } }
    static func stockholmHall(_ at: CGFloat) -> Sight { Sight(at, 18) { s in
        s.box(4, 26, 10, lit: true); s.taper(-9, 7.4, 6, 0, 31); s.columns(-9, 3, across: 4.4, 0.9, 31, 35); s.taper(-9, 5, 1, 35, 38.5); s.spire(-9, 38, 42)
    } }
    static func spiralSpire(_ at: CGFloat) -> Sight { Sight(at, 11) { s in
        s.box(2, 18, 9); s.box(0, 6.4, 24)
        for i in 0..<6 { let u = CGFloat(i); s.taper(0, 6 - u, 4 - u * 0.6, 24 + u * 3, 27 + u * 3) }
        s.spire(0, 42, 46)
    } }
    static func stBasils(_ at: CGFloat) -> Sight { Sight(at, 18) { s in
        s.box(0, 32, 6); s.box(0, 6, 22); s.tri(0, 6, 22, 33); s.onion(0, 2.2, at: 32); s.spire(0, 34, 37)
        for (x, h, r) in [(-13, 11, 3), (13, 11, 3), (-7.4, 17, 3.6), (7.4, 17, 3.6), (-2.8, 12, 2.4), (3.4, 12, 2.4)] as [(CGFloat, CGFloat, CGFloat)] {
            s.box(x, r * 1.5, h); s.onion(x, r, at: h); s.spire(x, h + r * 1.2, h + r * 1.2 + 3, w: 0.5)
        }
    } }
    static func spasskaya(_ at: CGFloat) -> Sight { Sight(at, 13) { s in
        s.box(0, 24, 7); for i in 0..<6 { s.box(CGFloat(i) * 4.2 - 10.5, 2, 9, from: 7) }
        s.box(0, 8, 20); s.box(0, 5.8, 27); s.tri(0, 5, 27, 39); s.oval(0, 39.6, 2, 2)
    } }
    static func sevenSisters(_ at: CGFloat, _ k: CGFloat = 1) -> Sight { Sight(at, 18 * k) { s in
        s.box(0, 34 * k, 10 * k, lit: true); for x in [-14, 14] as [CGFloat] { s.box(x * k, 6 * k, 16 * k, lit: true); s.tri(x * k, 3 * k, 16 * k, 21 * k) }
        s.box(0, 15 * k, 22 * k, lit: true); s.box(0, 10 * k, 31 * k, lit: true); s.box(0, 6 * k, 36 * k); s.tri(0, 4 * k, 36 * k, 50 * k)
    } }
    static func duomo(_ at: CGFloat) -> Sight { Sight(at, 20) { s in
        s.poly([(-18, -1), (-18, 9), (-9, 14), (0, 20), (9, 14), (18, 9), (18, -1)])
        for (x, h) in [(-18, 16), (-13.5, 18), (-9, 21), (-4.5, 24), (4.5, 24), (9, 21), (13.5, 18), (18, 16)] as [Sketch.P] { s.tri(x, 1.7, 4, h) }
        s.tri(0, 4, 15, 37); s.hole(0, 3, 7); s.hole(-8, 2, 5); s.hole(8, 2, 5); s.hole(0, 2.6, 14, from: 10)
    } }
    static func sail(_ at: CGFloat, _ h: CGFloat = 36) -> Sight { Sight(at, 8, skirt: 10) { s in
        s.shape((-6, -1), [((-7, h * 0.7), (2, h)), ((6, h * 0.6), (6, -1))]); s.spire(2, h - 2, h + 12)
        s.d.bodies.append(CGRect(x: s.x - 4, y: s.g - h * 0.6, width: 8, height: h * 0.6))
    } }
    static func campanile(_ at: CGFloat) -> Sight { Sight(at, 24) { s in
        s.box(-17, 6, 28); s.box(-17, 7, 32.4, from: 28); s.hole(-17, 4, 31.6, from: 28.6); s.tri(-17, 6, 32.4, 42)
        s.box(8, 28, 8); for (x, r) in [(-2, 3), (8, 4.4), (18, 3)] as [Sketch.P] { s.box(x, r * 1.8, 10); s.dome(x, r, at: 10, tall: 1.3); s.spire(x, 10 + r, 13.6 + r * 1.3) }
        for x in [-2, 3, 8, 13, 18] as [CGFloat] { s.hole(x, 2.8, 5) }
    }.joined() }
    static func salute(_ at: CGFloat) -> Sight { Sight(at, 15) { s in
        s.box(0, 26, 8); s.box(0, 14, 13); s.dome(0, 7, at: 13, tall: 1.15); s.box(0, 2, 24, from: 20); s.box(9.6, 5, 12); s.dome(9.6, 3, at: 12, tall: 1.2); s.spire(0, 24, 27)
    } }
    static func rialto(_ at: CGFloat) -> Sight { Sight(at, 18) { s in
        s.poly([(-18, -1), (-17, 3), (-3, 11), (3, 11), (17, 3), (18, -1)]); s.box(0, 6, 15); s.tri(0, 7, 15, 18); s.eye(0, -1, 19, 15); s.hole(0, 2.6, 13.6, from: 11)
    }.over(12) }
    static func frauenkirche(_ at: CGFloat) -> Sight { Sight(at, 17) { s in
        s.box(6, 20, 13); s.poly([(-4, 13), (-3, 20), (14, 20), (16, 13)])
        for x in [-11.4, -3] as [CGFloat] { s.box(x, 6.6, 31, lit: true); s.dome(x, 3.5, at: 31, tall: 1.5); s.spire(x, 36, 39) }
    }.joined() }
    static func podTower(_ at: CGFloat, _ h: CGFloat = 36, pod: CGFloat = 7, tip: CGFloat = 50) -> Sight { Sight(at, pod / 2 + 3) { s in
        s.taper(0, 4, 2, 0, h); s.poly([(-1, h - 5), (-pod / 2, h - 1), (-pod / 2, h + 2), (pod / 2, h + 2), (pod / 2, h - 1), (1, h - 5)])
        s.box(0, pod * 0.5, h + 5, from: h); s.spire(0, h + 4, tip, w: 0.9)
    } }
    static func cologne(_ at: CGFloat) -> Sight { Sight(at, 19) { s in
        s.box(5, 26, 14); s.poly([(-3, 14), (-3, 21), (16, 21), (18, 14)]); s.tri(8, 2.4, 20, 31)
        for x in [-13, -4.6] as [CGFloat] { s.box(x, 7.4, 27); s.tri(x, 6.4, 27, 49); for e in [-3, 3] as [CGFloat] { s.tri(x + e, 1.6, 27, 34) }; s.hole(x, 1.8, 23, from: 15) }
    }.joined() }
    static func archBridge(_ at: CGFloat, spans: Int = 3) -> Sight { Sight(at, CGFloat(spans) * 8 + 2) { s in
        s.box(0, CGFloat(spans) * 16 + 2, 5, from: 3.4)
        for i in 0..<spans { let c = (CGFloat(i) - CGFloat(spans - 1) / 2) * 16
            s.arc((c - 8, 4), (c, 19), (c + 8, 4), 1.2); for e in [-4, 0, 4] as [CGFloat] { s.spire(c + e, 4, e == 0 ? 11.4 : 9.4, w: 0.4) }; s.box(c - 8, 1.6, 5) }
        s.box(CGFloat(spans) * 8, 1.6, 5)
    }.over(CGFloat(spans) * 8 - 3) }
    static func castleRock(_ at: CGFloat) -> Sight { Sight(at, 32) { s in
        s.poly([(-32, -1), (-27, 9), (-20, 19), (14, 20), (22, 12), (32, -1)])
        s.box(-4, 34, 24, from: 18); s.box(-12, 9, 28, from: 18); s.box(4, 8, 30, from: 18); s.dome(-19, 4, at: 18, tall: 1.2); s.tri(4, 4, 30, 33)
        for i in 0..<5 { s.box(CGFloat(i) * 3 + 8.6, 1.5, 22.6, from: 10) }; s.poly([(6, 18), (6, 21), (22.4, 21), (22.4, 11)])
    } }
    static func gothicMonument(_ at: CGFloat) -> Sight { Sight(at, 10) { s in
        s.taper(0, 15, 9, 0, 14); s.taper(0, 8, 5, 14, 24); s.tri(0, 5, 24, 40); s.hole(0, 4, 9)
        for (x, a, b) in [(-7, 6, 16), (7, 6, 16), (-4, 14, 26), (4, 14, 26)] as [(CGFloat, CGFloat, CGFloat)] { s.tri(x, 2, a, b) }
    } }
    static func overhang(_ at: CGFloat) -> Sight { Sight(at, 7, skirt: 12) { s in
        s.box(-1, 7.4, 24, lit: true); s.box(0, 9.4, 44, from: 23, lit: true); s.spire(3.6, 44, 47)
    } }
    static func cylinder(_ at: CGFloat, _ w: CGFloat = 11, _ h: CGFloat = 24) -> Sight { Sight(at, w / 2 + 2, skirt: 6) { s in
        s.box(0, w, h, lit: true); s.box(0, w + 1.6, h, from: h - 2.4); s.box(0, w * 0.5, h + 2.4, from: h)
    } }
    static func stackedLibrary(_ at: CGFloat) -> Sight { Sight(at, 14) { s in
        s.box(0, 25, 8); s.box(-2, 22, 14, from: 8.6); s.box(2, 20, 20, from: 14.6); s.oval(2, 21, 10, 4)
    } }
    static func btTower(_ at: CGFloat) -> Sight { Sight(at, 5) { s in
        s.box(0, 4, 34); s.box(0, 6, 32, from: 24); s.box(0, 5.4, 22, from: 19); s.spire(0, 34, 42, w: 1)
    } }
    static func needle(_ at: CGFloat) -> Sight { Sight(at, 5) { $0.taper(0, 2.2, 0.4, 0, 54) } }
    static func customs(_ at: CGFloat) -> Sight { Sight(at, 22) { s in
        s.box(0, 42, 7); s.box(0, 10, 10); s.tri(0, 11, 10, 13); s.box(0, 5, 18); s.dome(0, 3, at: 18, tall: 1.4); s.spire(0, 22, 26, w: 1); s.box(-19, 5, 9); s.box(19, 5, 9)
    } }
    static func harpBridge(_ at: CGFloat) -> Sight { Sight(at, 22) { s in
        s.box(0, 42, 5, from: 3.6); s.arc((-12, 3), (-10, 20), (8, 32), 1.8)
        for i in 0..<9 { let u = CGFloat(i) / 8; s.stroke([(-11 + 17 * u, 12 + 19 * u), (-4 + 24 * u, 5)], 0.35) }
    }.over(17) }
    static func goldenDomes(_ at: CGFloat) -> Sight { Sight(at, 25) { s in
        s.box(6, 30, 10); for (x, h, r) in [(6, 18, 4.6), (-1.6, 14, 3), (13.6, 14, 3), (-7, 11, 2.6), (19, 11, 2.6)] as [(CGFloat, CGFloat, CGFloat)] {
            s.box(x, r * 1.4, h); s.onion(x, r, at: h); s.spire(x, h + r * 1.2, h + r * 1.2 + 3, w: 0.5) }
        s.box(-18, 8, 12); s.box(-18, 6, 22); s.box(-18, 4.4, 29); s.onion(-18, 3, at: 29); s.hole(-18, 2.4, 20, from: 14)
    }.joined() }

    // MARK: Middle East and Africa

    static func museumRing(_ at: CGFloat) -> Sight { Sight(at, 13) { s in
        s.poly([(-12, -1), (-8, 5), (8, 5), (12, -1)]); s.oval(0, 14, 21, 22); s.eye(1.6, 14, 8, 12)
    } }
    static func emiratesTowers(_ at: CGFloat) -> Sight { Sight(at, 11, skirt: 8) { s in
        s.box(-5, 6, 32, lit: true); s.poly([(-8, 32), (-8, 42), (-2, 32)]); s.spire(-7.6, 40, 47); s.box(5, 6, 25, lit: true); s.poly([(2, 25), (8, 34), (8, 25)]); s.spire(7.6, 32, 39)
    }.joined() }
    static func grandMosque(_ at: CGFloat) -> Sight { Sight(at, 36) { s in
        s.box(0, 60, 7); for i in 0..<9 { s.hole(CGFloat(i) * 6 - 24, 3.4, 5) }
        s.box(0, 24, 11); s.box(0, 12, 15); s.onion(0, 8, at: 15); s.spire(0, 25, 30)
        for x in [-12, 12] as [CGFloat] { s.box(x, 7, 12); s.onion(x, 4.6, at: 12); s.spire(x, 17.6, 21) }
        for x in [-21, -27, 21, 27] as [CGFloat] { s.dome(x, 2.4, at: 7, tall: 1.3) }
        for x in [-33, 33] as [CGFloat] { s.box(x, 4, 18); s.box(x, 3, 28); s.box(x, 4, 28.6, from: 27.4); s.box(x, 2, 34); s.onion(x, 1.8, at: 34); s.spire(x, 36, 39) }
    }.joined() }
    static func etihad(_ at: CGFloat) -> Sight { Sight(at, 16, skirt: 8) { s in
        for (x, h) in [(-12, 30), (-6, 38), (0.4, 46), (7, 41), (13, 33)] as [Sketch.P] { s.box(x, 5, h, lit: true); s.poly([(x - 2.5, h - 0.4), (x + 2.5, h + 5), (x + 2.5, h - 0.4)]) }
    } }
    static func hourglass(_ at: CGFloat) -> Sight { Sight(at, 9, skirt: 8) { s in
        s.shape((-7, -1), [((-2.6, 16), (-6, 33)), ((0, 34), (6, 33)), ((2.6, 16), (7, -1))]); s.d.bodies.append(CGRect(x: s.x - 3.6, y: s.g - 30, width: 7.2, height: 30))
    } }
    static func islamicMuseum(_ at: CGFloat) -> Sight { Sight(at, 18) { s in
        s.box(0, 32, 7); s.box(0, 23, 12); s.poly([(-9, 12), (-9, 16), (-6, 18), (6, 18), (9, 16), (9, 12)]); s.box(0, 8, 22); s.hole(-1.6, 1.8, 21, from: 19.4); s.hole(1.6, 1.8, 21, from: 19.4)
    } }
    static func kuwaitTowers(_ at: CGFloat) -> Sight { Sight(at, 19) { s in
        s.taper(-4, 5, 0.6, 0, 52); s.oval(-4, 20, 13, 13); s.oval(-4, 35, 7.4, 7.4)
        s.taper(8, 4.4, 0.6, 0, 42); s.oval(8, 22, 10, 10); s.taper(16, 2.6, 0.5, 0, 33)
    }.joined() }
    static func twinSails(_ at: CGFloat) -> Sight { Sight(at, 15) { s in
        s.shape((-13, -1), [((-12, 26), (-3, 44)), ((-3, 20), (-2.4, -1))]); s.shape((13, -1), [((12, 26), (3, 44)), ((3, 20), (2.4, -1))])
        for h in [13, 21, 29] as [CGFloat] { s.box(0, 8, h + 0.8, from: h); s.stroke([(0, h - 3), (0, h + 4)], 0.5); s.stroke([(-2.6, h + 1), (2.6, h + 1)], 0.5) }
    } }
    static func fountain(_ at: CGFloat) -> Sight { Sight(at, 8) { s in
        s.shape((-0.8, -1), [((-0.6, 30), (0.4, 52)), ((3, 48), (7, 36)), ((3.4, 38), (2.4, 30)), ((1, 18), (0.8, -1))])
    } }
    static func pyramids(_ at: CGFloat) -> Sight { Sight(at, 46) { s in
        s.tri(-18, 48, 0, 30); s.tri(14, 42, 0, 27); s.tri(36, 20, 0, 13)
    } }
    static func fort(_ at: CGFloat) -> Sight { Sight(at, 17) { s in
        s.box(0, 32, 8); s.box(0, 17, 18); for i in 0..<6 { s.box(CGFloat(i) * 3 - 7.5, 1.6, 20, from: 18) }
        for x in [-15, 15] as [CGFloat] { s.box(x, 4, 11) }; s.hole(0, 4, 7); for x in [-8, 8] as [CGFloat] { s.box(x, 3.6, 21.4) }
    } }
    static func tiltedDisc(_ at: CGFloat) -> Sight { Sight(at, 20) { s in
        s.shape((-19, -1), [((-10, 10), (17, 15)), ((20, 9), (19, -1))]); s.spire(-6, 0, 18, w: 1)
    } }
    static func herculesColumns(_ at: CGFloat) -> Sight { Sight(at, 32) { s in
        s.shape((-32, -1), [((-18, 14), (0, 14)), ((18, 14), (32, -1))]); s.box(-4, 17, 15, from: 12)
        for x in [-10, -4] as [CGFloat] { s.box(x, 2, 31, from: 14) }; s.box(-7, 9, 33.4, from: 31); s.box(2, 2, 22, from: 14)
    } }
    static func domeOfTheRock(_ at: CGFloat) -> Sight { Sight(at, 24) { s in
        s.poly([(-24, -1), (-22, 3), (22, 3), (24, -1)]); s.box(0, 31, 12); s.box(0, 33, 4); s.box(0, 15, 17.4); s.dome(0, 8.2, at: 17, tall: 1.12); s.spire(0, 26, 30.6); s.oval(0, 29, 1.8, 1.8)
        for x in [-12, -7.4, 7.4, 12] as [CGFloat] { s.hole(x, 2.4, 9.4, from: 5) }; s.hole(0, 4, 9, from: 3)
    } }
    static func alAqsa(_ at: CGFloat) -> Sight { Sight(at, 22) { s in
        s.box(0, 40, 8); s.tri(-2, 16, 8, 12.4); s.box(10, 8, 11.6); s.dome(10, 4.6, at: 11.4, tall: 1.2); s.spire(10, 16.6, 20.6)
        for i in 0..<6 { s.hole(CGFloat(i) * 6 - 16, 3.2, 5.4) }
    } }
    static func cityWall(_ at: CGFloat) -> Sight { Sight(at, 23) { s in
        s.box(0, 44, 9); for i in 0..<11 { s.box(CGFloat(i) * 4.2 - 21, 2.2, 11, from: 9) }
        s.box(-12, 9, 15); s.box(8, 9, 15); for x in [-15, -12, -9, 5, 8, 11] as [CGFloat] { s.box(x, 1.7, 17, from: 15) }; s.hole(-2, 5, 7)
    } }
    static func seaArch(_ at: CGFloat) -> Sight { Sight(at, 19) { s in
        s.poly([(-13, -1), (-14, 10), (-11, 19), (-2, 21), (6, 19), (9, 8), (8, -1)]); s.hole(-2.6, 8, 11); s.poly([(12, -1), (12.6, 9), (15, 14), (18, 9), (18, -1)])
    } }
    static func umayyad(_ at: CGFloat) -> Sight { Sight(at, 32) { s in
        s.box(0, 56, 9); s.box(0, 14, 12); s.tri(0, 15, 12, 17); s.box(0, 9, 19); s.dome(0, 5.6, at: 19, tall: 1.2); s.spire(0, 25, 29)
        for i in 0..<8 { let x = CGFloat(i) * 6.8 - 23.8; s.hole(x, 3.4, 5.6) }
        s.box(-28, 5.4, 24); s.box(-28, 3.4, 31); s.onion(-28, 2, at: 31); s.box(28, 5.4, 22); s.box(28, 3, 30); s.tri(28, 3.4, 30, 38)
    } }
    /// The Damascus Sword in Umayyad Square: a long blade pointing up from its hilt and
    /// crossguard, on a stepped plinth.
    static func damascusSword(_ at: CGFloat) -> Sight { Sight(at, 6, skirt: 8) { s in
        s.taper(0, 11, 8, 0, 3); s.box(0, 5, 6, from: 3); s.box(0, 1.6, 10, from: 6)
        s.box(0, 9, 11.2, from: 10); s.oval(0, 6.4, 2.6, 2.6); s.taper(0, 2.6, 0.3, 11, 46)
    } }
    static func splitDome(_ at: CGFloat) -> Sight { Sight(at, 20) { s in
        s.box(0, 38, 2.4)
        s.shape((-13, 2), [((-17, 12), (-9, 20)), ((-3, 25), (-2, 33)), ((-2, 14), (-2, 2))])
        s.shape((15, 2), [((19, 12), (11, 20)), ((5, 25), (4, 33)), ((4, 14), (4, 2))])
    }.joined() }
    static func azadi(_ at: CGFloat) -> Sight { Sight(at, 17) { s in
        s.shape((-16, -1), [((-7, 8), (-6, 20)), ((-6, 24), (-6.4, 34)), ((0, 35), (6.4, 34)), ((6, 24), (6, 20)), ((7, 8), (16, -1))])
        s.hole(0, 8, 13); for x in [-3.4, 0, 3.4] as [CGFloat] { s.box(x, 1.8, 36, from: 33) }
    } }
    static func hassan(_ at: CGFloat) -> Sight { Sight(at, 27) { s in
        s.box(6, 40, 10); s.box(8, 24, 14); s.poly([(-4, 14), (-1, 18), (17, 18), (20, 14)]); for i in 0..<5 { s.hole(CGFloat(i) * 6 - 2, 3.2, 6.6) }
        s.box(-17, 9, 43); s.box(-17, 4.6, 50); s.dome(-17, 1.9, at: 50, tall: 1.2); s.spire(-17, 51, 56); s.hole(-17, 3, 38, from: 30); s.hole(-17, 3, 25, from: 18)
    } }
    static func squareMinaret(_ at: CGFloat, _ h: CGFloat = 36, _ w: CGFloat = 8) -> Sight { Sight(at, 18) { s in
        s.box(6, 22, 7); s.tri(1, 7, 7, 9.6); s.tri(8, 7, 7, 9.6); s.tri(14, 6, 7, 9.6)
        s.box(-8, w, h); for i in 0..<3 { s.box(-8 + (CGFloat(i) - 1) * w * 0.38, w * 0.2, h + 1.6, from: h) }
        s.box(-8, w * 0.5, h + 6); s.dome(-8, w * 0.26, at: h + 6, tall: 1.2); s.spire(-8, h + 7, h + 12)
        s.hole(-8, w * 0.36, h - 4, from: h - 11); s.hole(-8, w * 0.28, h - 16, from: h - 21)
    } }
    static func threeLeaves(_ at: CGFloat) -> Sight { Sight(at, 16) { s in
        s.shape((-15, -1), [((-5, 10), (-1.4, 44)), ((1, 30), (-0.4, 20)), ((-3, 8), (-9, -1))]); s.shape((15, -1), [((5, 10), (1.4, 44)), ((-1, 30), (0.4, 20)), ((3, 8), (9, -1))])
        s.box(0, 1.8, 43); s.box(0, 6.6, 22, from: 18.6); s.dome(0, 2.4, at: 22)
    } }
    static func tallMinaret(_ at: CGFloat) -> Sight { Sight(at, 24) { s in
        s.box(8, 30, 8); s.box(8, 14, 13); s.dome(8, 6.6, at: 13, tall: 1.1); s.spire(8, 20, 24); s.box(-14, 5.6, 56, lit: true); s.box(-14, 3.6, 59)
    }.joined() }
    static func kicc(_ at: CGFloat) -> Sight { Sight(at, 13) { s in
        s.box(0, 10, 36, lit: true); s.poly([(-5, 34), (-7.4, 39), (7.4, 39), (5, 34)]); s.box(0, 1, 46); s.poly([(6, -1), (9, 12), (12, -1)])
    }.joined() }
    static func acacias(_ at: CGFloat) -> Sight { Sight(at, 17) { s in
        for (x, h, w) in [(-7, 13, 17), (8, 9, 12)] as [(CGFloat, CGFloat, CGFloat)] {
            s.box(x, 1.1, h); s.stroke([(x, h * 0.55), (x - w * 0.28, h)], 0.7); s.stroke([(x, h * 0.6), (x + w * 0.28, h)], 0.7); s.oval(x, h + 1, w, 4)
        }
    }.amongHouses() }
    static func tableMountain(_ at: CGFloat) -> Sight { .mountain(at, close: true, [(-104, -1), (-92, 9), (-84, 22), (-78, 29), (-70, 20), (-60, 16), (-51, 25), (-46, 33), (-40, 35.6), (-30, 36.2), (-10, 36), (14, 36.6), (30, 36.4), (38, 35.6), (44, 31), (51, 22), (58, 18), (64, 24), (70, 27), (76, 20), (88, 10), (104, -1)]) }
    static func johannesburg(_ at: CGFloat) -> Sight { Sight(at, 8) { s in
        s.box(0, 3.4, 48); s.box(0, 7, 42, from: 36); s.box(0, 6, 46, from: 43); s.spire(0, 48, 53)
    } }
    static func theatre(_ at: CGFloat) -> Sight { Sight(at, 19) { s in
        s.shape((-18, 10), [((0, 2), (18, 10)), ((19, 14), (17, 15)), ((0, 7), (-17, 15)), ((-19, 14), (-18, 10))]); s.poly([(-13, -1), (-15, 9), (0, 7), (15, 9), (13, -1)])
    } }
    static func lighthouse(_ at: CGFloat) -> Sight { Sight(at, 24) { s in
        s.shape((-24, -1), [((-10, 17), (0, 17)), ((10, 17), (24, -1))]); s.taper(0, 4.4, 3.2, 15, 27); s.box(0, 5, 28, from: 27); s.box(0, 2.8, 31, from: 28); s.dome(0, 1.8, at: 31)
    } }

    // MARK: Asia

    static func quaid(_ at: CGFloat) -> Sight { Sight(at, 22) { s in
        s.poly([(-22, -1), (-19, 4), (19, 4), (22, -1)]); s.taper(0, 23, 19, 4, 18); s.dome(0, 8.6, at: 18, tall: 1.12); s.spire(0, 27, 31); s.hole(0, 6, 14.4, from: 4)
    } }
    static func minarPakistan(_ at: CGFloat) -> Sight { Sight(at, 15) { s in
        s.box(0, 27, 2.6); for (w, h) in [(17, 6), (12, 10)] as [Sketch.P] { s.poly([(-w / 2, 2), (-w / 2 - 1.6, h), (-w / 4, h - 2), (0, h + 1), (w / 4, h - 2), (w / 2 + 1.6, h), (w / 2, 2)]) }
        s.taper(0, 6, 3, 8, 40); for h in [18, 27, 35] as [CGFloat] { s.box(0, 6, h + 1, from: h) }; s.box(0, 5, 42, from: 40); s.dome(0, 2.2, at: 42, tall: 1.3); s.spire(0, 44, 49)
    } }
    static func badshahi(_ at: CGFloat) -> Sight { Sight(at, 33) { s in
        s.box(0, 48, 9); s.box(0, 13, 13.6); s.hole(0, 6.6, 10.4); for x in [-19, -12.6, 12.6, 19] as [CGFloat] { s.hole(x, 3.8, 6.6) }
        for (x, h, r) in [(0, 14, 6.4), (-13, 10, 5), (13, 10, 5)] as [(CGFloat, CGFloat, CGFloat)] { s.onion(x, r, at: h); s.spire(x, h + r * 1.2, h + r * 1.2 + 4) }
        for x in [-30, 30] as [CGFloat] { s.taper(x, 5, 3.8, 0, 33); s.box(x, 5.2, 34, from: 33); s.columns(x, 3, across: 3.6, 0.7, 34, 37); s.onion(x, 2.4, at: 37) }
    } }
    static func faisalMosque(_ at: CGFloat) -> Sight { Sight(at, 31) { s in
        s.poly([(-25, -1), (-22, 3), (0, 28), (22, 3), (25, -1)]); s.poly([(-25, -1), (-17, 13), (-9, 15), (0, 28), (9, 15), (17, 13), (25, -1)])
        s.gap([(-12, -1), (-5, 8), (0, 21), (-1.4, 8), (-3, -1)]); s.gap([(12, -1), (5, 8), (0, 21), (1.4, 8), (3, -1)])
        for x in [-28.6, -21, 21, 28.6] as [CGFloat] { s.taper(x, 2.4, 1.8, 0, 35); s.tri(x, 2.2, 35, 45) }
    }.joined() }
    static func indiaGate(_ at: CGFloat) -> Sight { Sight(at, 13) { s in
        s.box(0, 20, 21); s.box(0, 22, 18.4, from: 16.6); s.box(0, 14, 24); s.box(0, 8, 26); s.hole(0, 8, 15); s.box(0, 24, 2)
        s.gap([(-4, -3), (4, -3), (4, 3), (-4, 3)])
    } }
    static func qutub(_ at: CGFloat) -> Sight { Sight(at, 9) { s in
        s.taper(0, 9, 3, 0, 46); for (h, w) in [(16, 9), (26, 7.4), (34, 6), (41, 4.8)] as [Sketch.P] { s.box(0, w, h + 1.1, from: h) }; s.dome(0, 1.5, at: 46)
    } }
    static func lotusTemple(_ at: CGFloat) -> Sight { Sight(at, 18) { s in
        for (x, w, h) in [(-13, 9, 11), (13, 9, 11), (-7, 11, 17), (7, 11, 17), (0, 12, 22)] as [(CGFloat, CGFloat, CGFloat)] {
            s.shape((x - w / 2 + x * 0.1, -1), [((x - w * 0.6 + x * 0.1, h * 0.6), (x, h)), ((x + w * 0.6 + x * 0.1, h * 0.6), (x + w / 2 + x * 0.1, -1))])
        }
    } }
    static func tajMahal(_ at: CGFloat) -> Sight { Sight(at, 36) { s in
        s.box(0, 66, 3.6); s.box(0, 30, 17, from: 3); s.box(0, 11, 20); s.hole(0, 6.4, 15.6, from: 4)
        for x in [-11, 11] as [CGFloat] { s.hole(x, 3.2, 9, from: 4); s.hole(x, 3.2, 15.4, from: 10.6); s.box(x * 0.82, 3.4, 20); s.onion(x * 0.82, 2.9, at: 20) }
        s.box(0, 11, 23); s.onion(0, 8, at: 23); s.spire(0, 33, 38)
        for x in [-30, 30] as [CGFloat] { s.taper(x, 3.6, 2.4, 3, 28); for h in [11, 19, 27] as [CGFloat] { s.box(x, 4, h + 0.9, from: h) }; s.onion(x, 2, at: 29); s.spire(x, 31, 33.4) }
    } }
    static func gatewayOfIndia(_ at: CGFloat) -> Sight { Sight(at, 17) { s in
        s.box(0, 30, 16); s.box(0, 14, 19); s.hole(0, 7.6, 13.4); s.hole(-10.4, 3.4, 8.4); s.hole(10.4, 3.4, 8.4)
        for x in [-7.4, 7.4] as [CGFloat] { s.box(x, 2.4, 23); s.dome(x, 1.9, at: 23, tall: 1.4) }; for x in [-14, 14] as [CGFloat] { s.dome(x, 1.6, at: 16, tall: 1.4) }
    } }
    static func tajHotel(_ at: CGFloat) -> Sight { Sight(at, 23) { s in
        s.box(0, 42, 13, lit: true); s.box(0, 9, 17); s.dome(0, 4.8, at: 17, tall: 1.4); s.box(0, 1.6, 27, from: 23)
        for x in [-19.6, -8, 8, 19.6] as [CGFloat] { s.box(x, 3.4, 15.6); s.dome(x, 2.1, at: 15.6, tall: 1.5) }
    } }
    static func charminar(_ at: CGFloat) -> Sight { Sight(at, 15) { s in
        s.box(0, 22, 21); s.box(0, 24, 16.6, from: 15.4); s.hole(0, 11, 13); for i in 0..<5 { s.hole(CGFloat(i) * 3.6 - 7.2, 1.9, 20, from: 17.4) }
        for x in [-11, 11] as [CGFloat] { s.box(x, 4, 33); for h in [16, 22, 28] as [CGFloat] { s.box(x, 5.8, h + 1.1, from: h) }; s.onion(x, 2.6, at: 33); s.spire(x, 36, 39) }
        for x in [-5.6, 5.6] as [CGFloat] { s.box(x, 2.2, 29, from: 20); s.onion(x, 1.7, at: 29) }
    } }
    static func victoriaMemorial(_ at: CGFloat) -> Sight { Sight(at, 26) { s in
        s.box(0, 48, 8); s.box(0, 18, 13); s.box(0, 11, 16); s.dome(0, 6.2, at: 16, tall: 1.15); s.box(0, 1.6, 28, from: 23)
        for x in [-21, -11, 11, 21] as [CGFloat] { s.box(x, 4, 13); s.dome(x, 2.4, at: 13, tall: 1.2) }; s.hole(0, 5, 9.4); for x in [-16, 16] as [CGFloat] { s.hole(x, 3, 6) }
    } }
    static func cantilever(_ at: CGFloat) -> Sight { Sight(at, 42) { s in
        s.box(0, 82, 7, from: 5.2)
        for k in [-1, 1] as [CGFloat] {
            s.stroke([(k * 20, -1), (k * 20, 29)], 2); s.arc((k * 20, 29), (k * 12, 15), (0, 14), 1.2); s.arc((k * 20, 29), (k * 30, 20), (k * 41, 7), 1.2)
            for (a, b) in [(5, 14.4), (10, 16.6), (15, 21), (25, 23.4), (31, 17), (36, 11.4)] as [Sketch.P] { s.spire(k * a, 6, b, w: 0.5) }
            for (a, b, c) in [(0, 5, 14.4), (5, 10, 16.6), (10, 15, 21), (15, 20, 29), (25, 20, 29), (31, 25, 23.4), (36, 31, 17)] as [(CGFloat, CGFloat, CGFloat)] { s.stroke([(k * a, 6), (k * b, c)], 0.4) }
        }
    }.over(31) }
    static func sangsad(_ at: CGFloat) -> Sight { Sight(at, 25) { s in
        s.box(0, 46, 11); for x in [-17, -8, 8, 17] as [CGFloat] { s.box(x, 7.6, 17) }; s.box(0, 12, 21)
        s.eye(0, 13, 7, 7); for x in [-17, 17] as [CGFloat] { s.eye(x, 10, 4.6, 4.6) }; for x in [-8, 8] as [CGFloat] { s.gap([(x - 2.4, 6), (x, 12), (x + 2.4, 6)]) }
    } }
    static func martyrs(_ at: CGFloat) -> Sight { Sight(at, 18) { s in
        for (w, h) in [(34, 9), (26, 15), (19, 22), (12, 30)] as [Sketch.P] { s.shape((-w / 2, -1), [((-w * 0.12, h * 0.4), (0, h)), ((w * 0.12, h * 0.4), (w / 2, -1))]) }
        s.tri(0, 6, 0, 42); s.gap([(-1.4, -1), (0, 16), (1.4, -1)])
    } }
    static func lotusTower(_ at: CGFloat) -> Sight { Sight(at, 8) { s in
        s.taper(0, 5, 2.4, 0, 34); s.shape((-1.4, 32), [((-7, 35), (-6.4, 42)), ((-3, 41), (0, 46)), ((3, 41), (6.4, 42)), ((7, 35), (1.4, 32))]); s.spire(0, 44, 56, w: 1)
    } }
    static func registan(_ at: CGFloat) -> Sight { Sight(at, 46) { s in
        for (c, w) in [(-29, 26), (0, 28), (29, 26)] as [Sketch.P] {
            s.box(c, w, 10); s.box(c, 13, 19); s.hole(c, 7, 14.6); for e in [-1, 1] as [CGFloat] { s.hole(c + e * w * 0.36, 2.8, 6.4) }
        }
        for x in [-43, -15.6, 15.6, 43] as [CGFloat] { s.taper(x, 3.6, 2.8, 0, 26); s.box(x, 4, 27.4, from: 26) }
        for x in [-37.6, 9.4, -9.4, 37.6] as [CGFloat] { s.box(x, 5, 13); s.dome(x, 3.4, at: 13, tall: 1.45) }
    } }
    static func watArun(_ at: CGFloat) -> Sight { Sight(at, 19) { s in
        s.box(0, 34, 3); s.taper(0, 24, 18, 3, 8); s.taper(0, 16, 10, 8, 15); s.shape((-5, 14), [((-2.6, 22), (-2.4, 34)), ((-1.8, 40), (0, 43)), ((1.8, 40), (2.4, 34)), ((2.6, 22), (5, 14))]); s.spire(0, 42, 47)
        for x in [-14, 14] as [CGFloat] { s.taper(x, 6, 4, 2, 8); s.shape((x - 2, 8), [((x - 1, 14), (x, 23)), ((x + 1, 14), (x + 2, 8))]) }
    } }
    static func chedi(_ at: CGFloat) -> Sight { Sight(at, 22) { s in
        s.box(-9, 11, 4); s.dome(-9, 4.8, at: 4, tall: 1.5); s.box(-9, 2.6, 13, from: 10); s.tri(-9, 2.4, 13, 28)
        s.box(9, 22, 8); s.eaves(9, 25, 8, 15, top: 14); s.eaves(9, 17, 13, 20, top: 8); s.tri(9, 2, 19, 30)
    } }
    static func pixelTower(_ at: CGFloat) -> Sight { Sight(at, 7, skirt: 14) { s in
        s.box(0, 10, 44, lit: true); for (x, h) in [(-4.4, 32), (4.2, 25), (-4.4, 18), (4.4, 38)] as [Sketch.P] { s.gap([(x - 1.2, h), (x + 1.2, h), (x + 1.2, h + 3), (x - 1.2, h + 3)]) }
    } }
    static func merdeka(_ at: CGFloat) -> Sight { Sight(at, 8, skirt: 14) { s in
        s.poly([(-6.4, -1), (-5, 30), (-5.4, 44), (0, 49), (3.6, 42), (5, 30), (6.4, -1)]); s.tri(-1, 2.2, 46, 60); s.d.bodies.append(CGRect(x: s.x - 4.6, y: s.g - 38, width: 9, height: 38))
    } }
    static func marinaBay(_ at: CGFloat) -> Sight { Sight(at, 27) { s in
        for x in [-15, 0, 15] as [CGFloat] { s.taper(x, 8.6, 6, 0, 31, lit: true) }
        s.shape((-21, 34.6), [((-18, 31), (-10, 31)), ((8, 31), (21, 31.4)), ((25, 32.4), (26, 35)), ((4, 35.4), (-21, 34.6))]); s.box(0, 22, 36, from: 34)
    } }
    static func supertrees(_ at: CGFloat) -> Sight { Sight(at, 17) { s in
        for (x, h, w) in [(-9, 19, 13), (1, 25, 15), (10, 16, 11)] as [(CGFloat, CGFloat, CGFloat)] {
            s.shape((x - w / 2, h + 1), [((x - 1, h * 0.75), (x - 1.2, h * 0.4)), ((x - 1.2, 2), (x - 1.8, -1)), ((x, 0), (x + 1.8, -1)), ((x + 1.2, 2), (x + 1.2, h * 0.4)), ((x + 1, h * 0.75), (x + w / 2, h + 1)), ((x, h - 2), (x - w / 2, h + 1))])
        }
    } }
    static func monas(_ at: CGFloat) -> Sight { Sight(at, 15) { s in
        s.poly([(-7, -1), (-5.6, 5), (-13, 10), (-13, 11.6), (13, 11.6), (13, 10), (5.6, 5), (7, -1)]); s.taper(0, 5, 2.2, 11, 42); s.box(0, 5.4, 43.6, from: 42)
        s.shape((-2, 43), [((-3, 47), (0.4, 51)), ((3, 46), (2, 43))])
    } }
    static func istiqlal(_ at: CGFloat) -> Sight { Sight(at, 25) { s in
        s.box(-3, 40, 12); s.columns(-3, 12, across: 40, 1.2, 12, 13.4); s.dome(-3, 10.4, at: 12, tall: 1); s.spire(-3, 22, 28); s.box(21, 3, 38); s.box(21, 4, 31, from: 29.6); s.tri(21, 2.4, 38, 46)
        for i in 0..<8 { s.hole(CGFloat(i) * 4.8 - 19.8, 2.4, 8.6, from: 2) }
    } }
    static func bitexco(_ at: CGFloat) -> Sight { Sight(at, 9, skirt: 10) { s in
        s.shape((-5.4, -1), [((-7, 26), (0.6, 46)), ((6.4, 30), (5.4, -1))]); s.oval(6, 32, 8, 1.8); s.spire(0.6, 45, 51); s.d.bodies.append(CGRect(x: s.x - 4, y: s.g - 28, width: 8, height: 28))
    } }
    static func bundled(_ at: CGFloat) -> Sight { Sight(at, 9, skirt: 12) { s in
        for (x, h) in [(-6, 26), (6, 30), (-3.4, 37), (3.4, 41), (0, 47)] as [Sketch.P] { s.box(x, 3.6, h, lit: true) }; s.spire(0, 47, 59, w: 1)
    } }
    static func bankOfChina(_ at: CGFloat) -> Sight { Sight(at, 8, skirt: 14) { s in
        s.poly([(-6, -1), (-6, 26), (-3, 31), (-3, 37), (0, 42), (0, 46), (3, 49), (6, 44), (6, -1)]); s.spire(2, 48, 58, w: 0.6); s.spire(4, 46, 58, w: 0.6); s.d.bodies.append(CGRect(x: s.x - 5, y: s.g - 25, width: 10, height: 25))
        s.gap([(-5.4, 6), (5.4, 15.4), (5.4, 14.6), (-4.6, 6)]); s.gap([(-5.4, 16.4), (5.4, 25.6), (5.4, 24.8), (-4.6, 16.4)])
    } }
    static func ifc(_ at: CGFloat, _ h: CGFloat = 46) -> Sight { Sight(at, 7, skirt: 14) { s in
        s.box(0, 10, h * 0.7, lit: true); s.box(0, 8.4, h * 0.9, lit: true); s.box(0, 6.6, h); for x in [-3, -1, 1, 3] as [CGFloat] { s.tri(x, 1.6, h - 1, h + 3.4) }
    } }
    static func orientalPearl(_ at: CGFloat) -> Sight { Sight(at, 12) { s in
        s.stroke([(-9, -1), (-2, 13)], 1.5); s.stroke([(9, -1), (2, 13)], 1.5); for x in [-2, 0, 2] as [CGFloat] { s.box(x, 1.1, 34) }
        s.oval(0, 13, 12, 12); s.oval(0, 33, 8, 8); s.oval(0, 41, 3.4, 3.4); for h in [20, 23.4, 26.6] as [CGFloat] { s.oval(0, h, 4.8, 2) }; s.spire(0, 36, 48, w: 1.5); s.spire(0, 48, 58)
    } }
    static func bottleOpener(_ at: CGFloat) -> Sight { Sight(at, 7, skirt: 14) { s in s.taper(0, 11, 7.4, 0, 48, lit: true); s.gap([(-2.4, 46), (2.4, 46), (1.8, 41), (-1.8, 41)]) } }
    static func twisted(_ at: CGFloat) -> Sight { Sight(at, 8, skirt: 14) { s in
        s.shape((-6.6, -1), [((-5.4, 30), (-2.8, 58)), ((0, 58), (2.6, 55)), ((5.4, 30), (6.6, -1))]); s.d.bodies.append(CGRect(x: s.x - 4, y: s.g - 40, width: 8, height: 40))
    } }
    static func templeOfHeaven(_ at: CGFloat) -> Sight { Sight(at, 22) { s in
        s.box(0, 42, 2); s.box(0, 34, 4); s.box(0, 27, 6); s.box(0, 16, 11); s.eaves(0, 25, 11, 16, top: 13); s.box(0, 12, 18); s.eaves(0, 19, 17.6, 23, top: 9); s.box(0, 8, 25); s.eaves(0, 14, 24, 33, top: 1.6); s.oval(0, 34, 2.2, 2.8)
    } }
    static func cctv(_ at: CGFloat) -> Sight { Sight(at, 14) { s in
        s.poly([(-12, -1), (-8.6, 35), (11, 30), (12, 20), (6, 18.6), (-0.6, 20), (-2.6, 8), (12, 6), (13, -1)])
    } }
    static func heavenlyGate(_ at: CGFloat) -> Sight { Sight(at, 25) { s in
        s.poly([(-24, -1), (-22.4, 10), (22.4, 10), (24, -1)]); for x in [-13, -7, 0, 7, 13] as [CGFloat] { s.hole(x, x == 0 ? 4.4 : 3.2, x == 0 ? 7 : 5.8) }
        s.columns(0, 10, across: 34, 1.3, 10, 14); s.eaves(0, 42, 14, 18, top: 30); s.box(0, 26, 20, from: 17); s.eaves(0, 34, 20, 26.4, top: 18)
    } }
    static func taipei101(_ at: CGFloat) -> Sight { Sight(at, 8, skirt: 12) { s in
        s.taper(0, 13, 9, 0, 15, lit: true); for i in 0..<7 { let h = 15 + CGFloat(i) * 4.4; s.taper(0, 7.6, 10, h, h + 4.4) }; s.box(0, 6, 49); s.box(0, 3.6, 52); s.spire(0, 52, 60, w: 1.1)
    } }
    static func tokyoTower(_ at: CGFloat) -> Sight { Sight(at, 13) { s in
        s.shape((-12, -1), [((-3, 12), (-1.6, 38)), ((0, 38), (1.6, 38)), ((3, 12), (12, -1))]); s.hole(0, 10, 8.6); s.box(0, 8.4, 22, from: 18.4); s.box(0, 4.4, 36, from: 34); s.tri(0, 2.2, 38, 54)
        s.gap([(-1.4, 11), (1.4, 11), (0.8, 17.4), (-0.8, 17.4)]); s.gap([(-0.8, 23.6), (0.8, 23.6), (0.5, 32), (-0.5, 32)])
    } }
    static func skytree(_ at: CGFloat) -> Sight { Sight(at, 8) { s in
        s.taper(0, 10, 4, 0, 42); s.poly([(-2, 38), (-5, 42), (-4.6, 45), (4.6, 45), (5, 42), (2, 38)]); s.box(0, 3, 50); s.poly([(-1.4, 49), (-3.4, 51.4), (-3, 53.4), (3, 53.4), (3.4, 51.4), (1.4, 49)]); s.spire(0, 53, 60, w: 1.2)
    } }
    static func pagoda(_ at: CGFloat) -> Sight { Sight(at, 12) { s in
        for i in 0..<5 { let u = CGFloat(i), h = u * 6.2; s.box(0, 10 - u, h + 4, from: h); s.eaves(0, 21 - u * 2, h + 3, h + 6.6, top: 10 - u) }; s.tri(0, 1.6, 30, 43)
    } }
    static func japaneseCastle(_ at: CGFloat) -> Sight { Sight(at, 19) { s in
        s.taper(0, 37, 29, 0, 9); for (w, h) in [(25, 9), (20, 16), (15, 23)] as [Sketch.P] { s.box(0, w, h + 5, from: h); s.eaves(0, w + 7, h + 3.6, h + 8, top: w * 0.75) }
        s.tri(0, 9, 13, 18); s.tri(0, 7, 28, 35); s.tri(-5.4, 1.2, 30, 34.4); s.tri(5.4, 1.2, 30, 34.4)
    } }
    static func umedaSky(_ at: CGFloat) -> Sight { Sight(at, 13) { s in
        for x in [-8, 8] as [CGFloat] { s.box(x, 7, 34, lit: true) }; s.box(0, 23, 37, from: 30); s.eye(0, 33.4, 6.6, 4.6); s.stroke([(-4, 20), (4, 30)], 0.9)
    } }
    static func tsutenkaku(_ at: CGFloat) -> Sight { Sight(at, 9) { s in
        s.poly([(-8, -1), (-3, 14), (-2, 28), (2, 28), (3, 14), (8, -1)]); s.hole(0, 7, 8); s.poly([(-2, 26), (-5, 29), (-5, 33), (5, 33), (5, 29), (2, 26)]); s.box(0, 5, 35.4); s.spire(0, 35, 41, w: 1)
    } }
    static func seoulTower(_ at: CGFloat) -> Sight { Sight(at, 34) { s in
        s.shape((-34, -1), [((-16, 19), (0, 19)), ((16, 19), (34, -1))]); s.taper(0, 3.6, 2.6, 17, 33); s.poly([(-1.4, 32), (-5.4, 34.6), (-5.4, 37.4), (-3.6, 39.4), (3.6, 39.4), (5.4, 37.4), (5.4, 34.6), (1.4, 32)]); s.spire(0, 39, 47, w: 1.7); s.spire(0, 47, 57)
    } }
    static func lotte(_ at: CGFloat) -> Sight { Sight(at, 7, skirt: 14) { s in
        s.shape((-6, -1), [((-5.6, 34), (-1.6, 58)), ((-0.6, 50), (0, 52)), ((0.6, 50), (1.6, 58)), ((5.6, 34), (6, -1))]); s.d.bodies.append(CGRect(x: s.x - 4, y: s.g - 38, width: 8, height: 38))
    } }
    static func palaceGate(_ at: CGFloat) -> Sight { Sight(at, 20) { s in
        s.taper(0, 35, 32, 0, 9); for x in [-8, 0, 8] as [CGFloat] { s.hole(x, 4.2, 6.4) }; s.columns(0, 7, across: 25, 1.4, 9, 13); s.eaves(0, 36, 12, 16.4, top: 23); s.box(0, 19, 19, from: 15); s.eaves(0, 29, 18.4, 25, top: 15)
    } }

    // MARK: Oceania

    static func operaHouse(_ at: CGFloat) -> Sight { Sight(at, 27) { s in
        s.box(0, 52, 4)
        // Shells: a full curved back, a sharp tip, a hollow front. The last one faces the others.
        for (x, w, h) in [(-25, 11, 12), (-17, 15, 20), (-6, 19, 28), (24, -13, 15)] as [(CGFloat, CGFloat, CGFloat)] {
            s.shape((x, 3.6), [((x + w * 0.08, h * 0.86), (x + w, h)), ((x + w * 0.5, h * 0.62), (x + w * 0.56, 3.6))])
        }
    } }
    static func harbourBridge(_ at: CGFloat) -> Sight { Sight(at, 40) { s in
        s.box(0, 78, 10, from: 8); s.arc((-29, 2), (0, 48), (29, 2), 1.3); s.arc((-29, 8), (0, 56), (29, 8), 1.3)
        for i in 1..<14 { let u = CGFloat(i) / 14, x = -29 + 58 * u, b = 2 + 4 * 23 * u * (1 - u), t = 8 + 4 * 24 * u * (1 - u)
            s.stroke([(x, b), (x, t)], 0.5); s.stroke([(x, b), (x + 4.1, t)], 0.4); if b > 10 { s.spire(x, 9, b, w: 0.4) } }
        for x in [-32, 32] as [CGFloat] { s.box(x, 5, 18) }
    }.over(28) }
    static func artsSpire(_ at: CGFloat) -> Sight { Sight(at, 13) { s in
        s.shape((-12, 2), [((-3, 5), (0, 46)), ((3, 5), (12, 2)), ((0, -1), (-12, 2))]); s.box(0, 24, 2.4)
    } }
    static func flinders(_ at: CGFloat) -> Sight { Sight(at, 25) { s in
        s.box(0, 48, 9, lit: true); s.box(-13, 14, 12); s.dome(-13, 6, at: 12, tall: 1.15); s.box(-13, 1.8, 21.6, from: 18); s.hole(-13, 6.4, 7.6); s.box(19, 6, 18); s.dome(19, 3.4, at: 18, tall: 1.2)
    } }
}

extension Sight {
    /// Hagia Sophia: a broad shallow dome stepping down through half domes, four heavy minarets.
    static func hagiaSophia(_ at: CGFloat) -> Sight { Sight(at, 25) { s in
        s.box(0, 38, 9); s.box(0, 27, 13); s.dome(-10, 6, at: 12, tall: 0.8); s.dome(10, 6, at: 12, tall: 0.8); s.box(0, 17, 17.6)
        s.dome(0, 8.4, at: 17.4, tall: 0.75); s.spire(0, 23, 27); for x in [-22, -17, 17, 22] as [CGFloat] { s.minaret(x, abs(x) > 20 ? 33 : 30, 2.7) }
    }.joined() }
    /// A wide, low stadium roof.
    static func oratoryDome(_ at: CGFloat) -> Sight { Sight(at, 15) { s in s.box(0, 27, 6); s.dome(0, 13, at: 6, tall: 0.75) } }
    /// The skyline of everywhere else: a mosque at the heart of a quiet city.
    static func neighbourhoodMosque(_ at: CGFloat) -> Sight { Sight(at, 27) { s in
        s.box(0, 40, 9); s.box(0, 21, 12.6); s.box(0, 14, 16); s.dome(0, 8, at: 16, tall: 1.15); s.spire(0, 25, 30); s.oval(0, 28.4, 1.7, 1.7)
        for x in [-14, 14] as [CGFloat] { s.dome(x, 4, at: 9, tall: 1.1) }
        for x in [-15, -9, 0, 9, 15] as [CGFloat] { s.hole(x, 2.8, 6) }; for x in [-23, 23] as [CGFloat] { s.minaret(x, 40, 2.6) }
    } }
}

/// The first cities' landmarks, drawn in `CitySkyline`.
extension Sight {
    static func willis(_ at: CGFloat) -> Sight { Sight(at, 9, skirt: 16) { CitySkyline.willis(&$0.d, $0.x, $0.g) } }
    static func hancock(_ at: CGFloat) -> Sight { Sight(at, 7, skirt: 14) { CitySkyline.hancock(&$0.d, $0.x, $0.g) } }
    static func trump(_ at: CGFloat) -> Sight { Sight(at, 5, skirt: 14) { CitySkyline.trump(&$0.d, $0.x, $0.g) } }
    static func aon(_ at: CGFloat) -> Sight { Sight(at, 5, skirt: 16) { CitySkyline.aon(&$0.d, $0.x, $0.g) } }
    static func empireState(_ at: CGFloat) -> Sight { Sight(at, 9, skirt: 12) { CitySkyline.empireState(&$0.d, $0.x, $0.g) } }
    static func oneWTC(_ at: CGFloat) -> Sight { Sight(at, 8, skirt: 14) { CitySkyline.oneWTC(&$0.d, $0.x, $0.g) } }
    static func chrysler(_ at: CGFloat) -> Sight { Sight(at, 6, skirt: 14) { CitySkyline.chrysler(&$0.d, $0.x, $0.g) } }
    static func shard(_ at: CGFloat) -> Sight { Sight(at, 9, skirt: 8) { CitySkyline.shard(&$0.d, $0.x, $0.g) } }
    static func bigBen(_ at: CGFloat) -> Sight { Sight(at, 5, skirt: 0) { CitySkyline.bigBen(&$0.d, $0.x, $0.g) } }
    static func gherkin(_ at: CGFloat) -> Sight { Sight(at, 6, skirt: 8) { CitySkyline.gherkin(&$0.d, $0.x, $0.g) } }
    static func eiffel(_ at: CGFloat) -> Sight { Sight(at, 17) { s in
        s.shape((-15.5, -1), [((-6, 10), (-3, 27)), ((-1.4, 40), (-0.6, 54)), ((0, 54.4), (0.6, 54)), ((1.4, 40), (3, 27)), ((6, 10), (15.5, -1))])
        s.hole(0, 14, 10.6); s.gap([(-3.2, 14.6), (3.2, 14.6), (1.5, 23.6), (-1.5, 23.6)])
        s.box(0, 14.4, 13.8, from: 11.8); s.box(0, 7, 25.4, from: 23.8); s.box(0, 2.6, 50.6, from: 49); s.spire(0, 54, 59, w: 0.6)
    } }
    static func burjKhalifa(_ at: CGFloat) -> Sight { Sight(at, 8, skirt: 10) { CitySkyline.burjKhalifa(&$0.d, $0.x, $0.g) } }
    static func burjAlArab(_ at: CGFloat) -> Sight { Sight(at, 9, skirt: 0) { CitySkyline.burjAlArab(&$0.d, $0.x, $0.g) } }
    static func kingdomCentre(_ at: CGFloat) -> Sight { Sight(at, 9, skirt: 10) { CitySkyline.kingdomCentre(&$0.d, $0.x, $0.g) } }
    static func faisaliah(_ at: CGFloat) -> Sight { Sight(at, 7, skirt: 8) { CitySkyline.faisaliah(&$0.d, $0.x, $0.g) } }
    static func cnTower(_ at: CGFloat) -> Sight { Sight(at, 6, skirt: 10) { CitySkyline.cnTower(&$0.d, $0.x, $0.g) } }
    static func spaceNeedle(_ at: CGFloat) -> Sight { Sight(at, 8, skirt: 0) { CitySkyline.spaceNeedle(&$0.d, $0.x, $0.g) } }
    static func transamerica(_ at: CGFloat) -> Sight { Sight(at, 6, skirt: 12) { CitySkyline.transamerica(&$0.d, $0.x, $0.g) } }
    static func salesforce(_ at: CGFloat) -> Sight { Sight(at, 6, skirt: 14) { CitySkyline.salesforce(&$0.d, $0.x, $0.g) } }
    static func petronas(_ at: CGFloat) -> Sight { Sight(at, 11, skirt: 10) { CitySkyline.petronas(&$0.d, $0.x, $0.g) }.joined() }
    static func galata(_ at: CGFloat) -> Sight { Sight(at, 5, skirt: 6) { CitySkyline.galata(&$0.d, $0.x, $0.g) } }
    static func cairoTower(_ at: CGFloat) -> Sight { Sight(at, 5, skirt: 6) { CitySkyline.cairoTower(&$0.d, $0.x, $0.g) } }
    static func citadelMosque(_ at: CGFloat) -> Sight { Sight(at, 18, skirt: 0) { CitySkyline.citadelMosque(&$0.d, $0.x, $0.g, rng: &$0.rng) }.joined() }
    static func gatewayArch(_ at: CGFloat) -> Sight { Sight(at, 26, skirt: 0) { CitySkyline.gatewayArch(&$0.d, $0.x, $0.g) }.amongHouses() }
}

/// Round two of the Middle East (iz, Dec 2026): Makkah, Madinah, Riyadh and Istanbul as people
/// picture them.
extension Sight {
    /// Abraj Al Bait: the clock tower, its clock and crescent, with three hotel towers either side
    /// stepping down, on one podium.
    static func abrajAlBait(_ at: CGFloat) -> Sight { Sight(at, 34) { s in
        s.box(0, 66, 11)
        for (x, w, h) in [(-28, 8, 22), (-19.5, 8.5, 28), (-10.5, 8.5, 33), (10.5, 8.5, 33), (19.5, 8.5, 28), (28, 8, 22)] as [(CGFloat, CGFloat, CGFloat)] {
            s.box(x, w, h, lit: true); s.tri(x, w * 0.9, h, h + 4.5)
        }
        s.box(0, 12.5, 40, lit: true); s.box(0, 14, 47.5, from: 39.5); s.eye(0, 43.6, 7, 7); s.oval(0, 43.6, 1.4, 1.4)
        s.taper(0, 12, 7, 47.5, 51.5); s.taper(0, 7, 2.4, 51.5, 56); s.spire(0, 56, 62, w: 0.9)
        s.oval(0, 63.6, 3.2, 3.2); s.eye(0.9, 64.2, 2.6, 2.6)
    }.joined() }
    /// Masjid al-Haram: the long arcade and its slim minarets with two balconies each, and the
    /// Kaaba at its heart, a cube standing clear of the arcade with the band of its kiswa cut
    /// across near the top so it reads as the Kaaba and not as one more building.
    static func haram(_ at: CGFloat) -> Sight { Sight(at, 30) { s in
        s.box(0, 62, 7); for i in 0..<10 { s.hole(CGFloat(i) * 6 - 27, 3.2, 5) }
        for (x, h) in [(-27, 34), (-22, 34), (-9.5, 30), (9.5, 30), (22, 34), (27, 34)] as [Sketch.P] { s.haramMinaret(x, h) }
        s.box(0, 11, 14); s.gap([(-4.8, 10.4), (4.8, 10.4), (4.8, 11.5), (-4.8, 11.5)])
    }.joined() }
    /// Al-Masjid an-Nabawi: the long hall, the dome over the Prophet's resting place ﷺ, the
    /// courtyard umbrellas, and seven of its minarets.
    static func nabawi(_ at: CGFloat) -> Sight { Sight(at, 58) { s in
        s.box(0, 104, 8); for i in 0..<15 { s.hole(CGFloat(i) * 6.6 - 46.2, 3.6, 5.6) }
        s.box(10, 12, 12); s.dome(10, 5.4, at: 12, tall: 1.25); s.spire(10, 18, 23)
        for x in [-22, -14, 24, 34] as [CGFloat] {
            s.spire(x, 0, 9.5, w: 0.6); s.poly([(x - 4.2, 9.2), (x, 11.6), (x + 4.2, 9.2), (x + 3.8, 8.6), (x - 3.8, 8.6)])
        }
        for (x, h) in [(-54, 44), (-45, 41), (-31, 39), (-6, 37), (18, 39), (42, 41), (51, 44)] as [Sketch.P] {
            s.box(x, 4.4, h * 0.42); s.box(x, 5.4, h * 0.42, from: h * 0.39); s.box(x, 3.4, h * 0.7); s.box(x, 4.4, h * 0.7, from: h * 0.67)
            s.box(x, 2.2, h * 0.86); s.onion(x, 1.5, at: h * 0.86); s.spire(x, h * 0.88, h + 1)
        }
    } }
    /// PIF Tower in the King Abdullah Financial District: a slab with a sloping, split crown.
    static func pifTower(_ at: CGFloat) -> Sight { Sight(at, 6, skirt: 12) { s in
        s.box(0, 10, 38, lit: true); s.poly([(-5, 37.7), (-5, 42), (5, 48), (5, 37.7)]); s.gap([(-5.5, 40.5), (5.5, 46.5), (5.5, 45), (-5.5, 39)])
    } }
    /// Al Majdoul Tower: a slim tower with the open window near its top.
    static func majdoul(_ at: CGFloat) -> Sight { Sight(at, 5.5, skirt: 12) { s in
        s.box(0, 9, 40, lit: true); s.gap([(-2.6, 27), (2.6, 27), (2.6, 34), (-2.6, 34)]); s.spire(0, 40, 44, w: 0.6)
    } }
    /// The Blue Mosque: its domes cascading down from the great one, and all six minarets.
    static func sultanAhmed(_ at: CGFloat) -> Sight { Sight(at, 37) { s in
        s.box(0, 44, 10); for x in [-16, 16] as [CGFloat] { s.dome(x, 3.2, at: 10) }
        s.box(0, 26, 13); for x in [-8.5, 8.5] as [CGFloat] { s.dome(x, 5.6, at: 13, tall: 0.95) }
        s.box(0, 16, 16); s.dome(0, 8.8, at: 16, tall: 0.95); s.spire(0, 24, 28)
        for (x, h) in [(-34, 33), (-27, 37), (-21, 37), (21, 37), (27, 37), (34, 33)] as [Sketch.P] {
            s.box(x, 2.3, h * 0.84)
            for b in [0.45, 0.6, 0.74] as [CGFloat] { s.box(x, 3.6, h * b + 0.8, from: h * b) }
            s.tri(x, 2.6, h * 0.84, h)
        }
    }.joined() }
}

extension Sketch {
    /// Makkah's minarets: slim, two balconies, a crescent on the tip.
    mutating func haramMinaret(_ dx: CGFloat, _ h: CGFloat) {
        box(dx, 2.2, h * 0.9); box(dx, 3.6, h * 0.45, from: h * 0.42); box(dx, 3.6, h * 0.72, from: h * 0.69)
        taper(dx, 2.2, 1.1, h * 0.9, h * 0.97); spire(dx, h * 0.97, h + 2, w: 0.5)
    }
}
