import SwiftUI

/// Recognisable, simplified skylines for the world's well-known cities. Each landmark is a few
/// flat shapes, enough to read at notch size. Anywhere else gets one skyline of its own.
struct City: Identifiable, Equatable {
    enum Region: String, CaseIterable {
        case middleEast = "Middle East", africa = "Africa", asia = "Asia", europe = "Europe"
        case northAmerica = "North America", southAmerica = "South America", oceania = "Oceania"
    }

    let id, name: String
    let region: Region
    let lat, lon: Double
    /// Tall ordinary buildings around the landmarks, or low ones.
    let dense: Bool
    /// Its landmarks are mosques already, so no others are added.
    let hasMosques: Bool
    /// The most important first: on a narrow widget the later ones give way.
    let sights: [Sight]

    init(_ id: String, _ name: String, _ region: Region, _ lat: Double, _ lon: Double,
         dense: Bool = false, mosques: Bool = false, _ sights: [Sight]) {
        self.id = id; self.name = name; self.region = region; self.lat = lat; self.lon = lon
        self.dense = dense; hasMosques = mosques; self.sights = sights
    }

    static func == (a: City, b: City) -> Bool { a.id == b.id }

    static func named(_ id: String) -> City? { all.first { $0.id == id } }

    /// The metro area the coordinates fall in (about 70 km), so suburbs get their city.
    static func near(latitude: Double, longitude: Double) -> City? {
        var best: (City, Double)?
        for c in all {
            let dLat = latitude - c.lat
            let dLon = (longitude - c.lon) * cos(latitude * .pi / 180)
            let km = 111 * (dLat * dLat + dLon * dLon).squareRoot()
            if km < 70, km < (best?.1 ?? .infinity) { best = (c, km) }
        }
        return best?.0
    }
}

/// Which skyline to show: the one for where you are, the one without a city, or one you like.
enum SkylineChoice {
    static let automatic = "auto", plain = "default"

    static func city(_ choice: String?, here: City?) -> City? {
        switch choice ?? automatic {
        case automatic: here
        case plain: nil
        case let id: City.named(id) ?? here
        }
    }
}

/// Silhouette plus the rectangles where windows may light up at night.
struct SkylineDrawing {
    var path = Path()
    var bodies: [CGRect] = []
    /// Where a river runs through, under the bridges.
    var water: [ClosedRange<CGFloat>] = []

    mutating func box(_ x: CGFloat, _ ground: CGFloat, w: CGFloat, h: CGFloat, windows: Bool = true) {
        let r = CGRect(x: x - w / 2, y: ground - h, width: w, height: h + 2)
        path.addRect(r)
        if windows { bodies.append(r) }
    }

    mutating func poly(_ pts: [CGPoint]) {
        guard let first = pts.first else { return }
        var p = Path()
        p.move(to: first)
        for pt in pts.dropFirst() { p.addLine(to: pt) }
        p.closeSubpath()
        path.addPath(p)
    }

    mutating func spire(_ x: CGFloat, from y: CGFloat, length: CGFloat, width: CGFloat = 0.8) {
        path.addRect(CGRect(x: x - width / 2, y: y - length, width: width, height: length + 0.5))
    }
}

enum CitySkyline {
    /// The landmarks, the city's mosques, and an unbroken city around them: low beside a
    /// landmark so its outline reads, rising between them, and a bank at each end of a bridge.
    static func build(city: City?, rng: inout SeededRandom, width w: CGFloat, ground g: CGFloat) -> SkylineDrawing {
        var d = SkylineDrawing()
        var sink: [CGPoint] = []
        // On a narrow scene only the landmarks that fit beside the first are kept.
        var placed: [Sight] = []
        for s in city?.sights ?? City.elsewhere where !s.isBehind {
            let x = s.at * w
            let fits = placed.isEmpty || (x - s.half > -4 && x + s.half < w + 4
                && placed.allSatisfy { abs($0.at * w - x) >= $0.half + s.half - 3 })
            if fits { placed.append(s) }
        }
        var plots: [Plot] = []
        var sights = Path()
        for s in placed {
            let x = s.at * w
            var sketch = Sketch(rng: rng, x: x, g: g)
            s.draw(&sketch)
            rng = sketch.rng
            let path = sketch.d.path, tall = g - path.boundingRect.minY
            sights = sights.union(path)
            d.bodies += sketch.d.bodies
            if let half = s.water {
                d.water.append(x - half ... x + half)
                // Low roofs under the approaches, then the bank, higher than the deck.
                plots.append(Plot(foot: x - half ... x + half, zone: x - s.half + 2 ... x + s.half - 2, low: 4.5, bank: true))
            } else {
                // Only what stands on the street keeps the houses off it: they run up to the foot
                // of a tower even where its top is wide, and in among trees.
                let street = path.intersection(Path(CGRect(x: 0, y: g - 5.5, width: w, height: 1))).boundingRect
                let foot = s.isGreen || street.isEmpty ? nil : street.minX + 0.5 ... max(street.minX + 0.5, street.maxX - 0.5)
                if let foot, s.podium > 0 { d.path.addRect(CGRect(x: foot.lowerBound, y: g - s.podium, width: foot.upperBound - foot.lowerBound, height: s.podium + 2)) }
                plots.append(Plot(foot: foot, zone: x - s.half ... x + s.half, low: min(11, max(5.5, tall * 0.3)), bank: false))
            }
        }

        // Every city has its mosques: one placed away from the landmarks, and a lone minaret
        // on the other side. Cities whose landmarks are already mosques skip this.
        var mosques = Path()
        if let city, !city.hasMosques {
            func free(_ x: CGFloat, _ half: CGFloat) -> Bool { placed.allSatisfy { abs($0.at * w - x) > $0.half + half } }
            var left = rng.chance(0.5)
            if !free(w * (left ? 0.1 : 0.9), 22) { left.toggle() }
            let mx = w * CGFloat(left ? rng.range(0.08, 0.12) : rng.range(0.88, 0.92))
            let tx = w * CGFloat(left ? rng.range(0.9, 0.95) : rng.range(0.05, 0.1))
            if free(mx, 22) {
                Skyline.mosque(&mosques, cx: mx, ground: g, scale: CGFloat(rng.range(0.6, 0.75)), rng: &rng, lights: &sink)
                let r = mosques.boundingRect
                plots.append(Plot(foot: r.minX + 1 ... r.maxX - 1, zone: r.minX - 5 ... r.maxX + 5, low: 7, bank: false))
            }
            if free(tx, 3) {
                Skyline.minaret(&mosques, x: tx, ground: g, height: CGFloat(rng.range(24, 32)), width: 2.6, rng: &rng)
                plots.append(Plot(foot: nil, zone: tx - 7 ... tx + 7, low: 8, bank: false))
            }
        }
        streets(&d, rng: &rng, width: w, ground: g, dense: city?.dense ?? true, around: plots)
        d.path = d.path.union(sights).union(mosques)
        return d
    }

    /// The ground a landmark takes: nothing is built on `foot`, and what's within `zone` stays low.
    private struct Plot {
        let foot: ClosedRange<CGFloat>?, zone: ClosedRange<CGFloat>
        let low: CGFloat
        /// A bridge: solid city stands at both ends of it.
        let bank: Bool
    }

    /// Ordinary buildings, shoulder to shoulder from edge to edge.
    private static func streets(_ d: inout SkylineDrawing, rng: inout SeededRandom, width w: CGFloat,
                                ground g: CGFloat, dense: Bool, around plots: [Plot]) {
        var x: CGFloat = -CGFloat(rng.range(1, 7))
        while x < w + 4 {
            if let f = plots.compactMap(\.foot).first(where: { $0.lowerBound <= x && x < $0.upperBound }) { x = f.upperBound; continue }
            let next = plots.compactMap(\.foot?.lowerBound).filter { $0 > x }.min() ?? .infinity
            var bw = CGFloat(rng.range(5, 12))
            if x + bw > next - 2 { bw = next - x }
            let mid = x + bw / 2
            // Taller towards downtown, with a tower now and then.
            let nearness = 1 - min(1, abs(mid - w * 0.5) / (w * 0.55))
            let usual = dense ? 11 + 12 * nearness : 8 + 7 * nearness
            var h = CGFloat(rng.range(6, Double(usual)))
            if rng.chance(dense ? 0.32 : 0.24) { h = usual + CGFloat(rng.range(2, dense ? 12 : 8)) }
            // Stepping up with distance from a landmark.
            for p in plots {
                let away = max(0, p.zone.lowerBound - mid, mid - p.zone.upperBound)
                if p.bank, away > 0, away < 22 { h = min(26, max(h, 13 + CGFloat(rng.range(0, 7)))) } else {
                    h = min(h, p.low + away * (p.bank ? 9 : 1.5) + CGFloat(rng.range(-1.5, 1.5)))
                }
            }
            h = max(3.5, h)
            d.box(mid, g, w: bw + 0.4, h: h)
            // Set back or with something on the roof, so the line isn't all plain blocks.
            if h > 12, bw > 6, rng.chance(0.4) { d.box(mid, g - h + 1, w: bw * 0.55, h: CGFloat(rng.range(3, 5)), windows: false) }
            else if bw > 5, rng.chance(0.2) { d.box(mid + bw * 0.2, g - h + 1, w: 2, h: 2.6, windows: false) }
            x += bw
        }
        // One outline, so the overlaps can't cancel out.
        d.path = d.path.union(Path())
    }

    /// The far city, lost in haze: an unbroken line of narrow towers, the odd dome and minaret.
    /// Different daily. Kept lower than the landmarks, so it never competes with their outlines.
    static func backdrop(city: City?, rng: inout SeededRandom, width w: CGFloat, ground g: CGFloat) -> SkylineDrawing {
        var d = SkylineDrawing()
        var x: CGFloat = -CGFloat(rng.range(0, 6))
        while x < w {
            let bw = CGFloat(rng.range(4, 9))
            let nearness = 1 - min(1, abs(x - w * 0.5) / (w * 0.55))
            var h = CGFloat(rng.range(9, 14 + (city?.dense ?? false ? 14 : 7) * nearness))
            if rng.chance(0.16) { h += CGFloat(rng.range(4, 8)) }
            if rng.chance(0.1) {
                let wall = CGFloat(rng.range(8, 11)), r = CGFloat(rng.range(4, 5.5))
                d.box(x + r, g, w: r * 2 + 0.4, h: wall, windows: false)
                Skyline.dome(&d.path, cx: x + r, base: g - wall, r: r - 0.6)
                x += r * 2
                continue
            }
            if rng.chance(0.07) { Skyline.minaret(&d.path, x: x + 2, ground: g, height: CGFloat(rng.range(18, 23)), width: 2, rng: &rng) }
            d.box(x + bw / 2, g, w: bw + 0.4, h: h)
            x += bw
        }
        return d
    }

    /// The hills a city sits under.
    static func hills(city: City?, width w: CGFloat, ground g: CGFloat) -> Path {
        (city?.sights ?? []).filter(\.isBehind).reduce(into: Path()) { p, s in
            var sketch = Sketch(rng: SeededRandom(seed: 1), x: s.at * w, g: g)
            s.draw(&sketch)
            p.addPath(sketch.d.path)
        }
    }

    /// The near rooftops: low and dark, with a small dome or two. Chicago gets the Bean.
    static func foreground(city: City?, rng: inout SeededRandom, width w: CGFloat, ground g: CGFloat,
                           water: [ClosedRange<CGFloat>]) -> SkylineDrawing {
        var d = SkylineDrawing()
        let beanX: CGFloat? = city?.id == "chicago" ? w * 0.42 : nil
        var x: CGFloat = -2
        while x < w + 4 {
            if let bx = beanX, abs(x - bx) < 14 { x += 3; continue }
            // Open at the river, so the water shows.
            if let r = water.first(where: { $0.lowerBound - 8 < x + 6 && x < $0.upperBound + 6 }) { x = r.upperBound + 6; continue }
            var bw = CGFloat(rng.range(8, 20))
            if let r = water.first(where: { $0.lowerBound > x }) { bw = min(bw, max(6, r.lowerBound - 6 - x)) }
            let h = CGFloat(rng.range(2, 7))
            if rng.chance(0.07) {
                Skyline.dome(&d.path, cx: x + 6, base: g - h, r: CGFloat(rng.range(3, 4.5)))
            }
            if rng.chance(0.75) { d.box(x + bw / 2, g, w: bw, h: h, windows: false) }
            x += bw
        }
        if let bx = beanX {
            // Cloud Gate: a low, wide, rounded bean resting on the plaza.
            d.path.addRoundedRect(in: CGRect(x: bx - 6, y: g - 4.5, width: 12, height: 5),
                                  cornerSize: CGSize(width: 5.5, height: 2.6))
        }
        return d
    }

    // MARK: St. Louis

    static func gatewayArch(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        // A catenary as tall as it is wide, drawn as a tapering stroke.
        let h: CGFloat = 46, half: CGFloat = 23
        var arch = Path()
        let steps = 40
        for i in 0...steps {
            let u = CGFloat(i) / CGFloat(steps) * 2 - 1          // -1 ... 1
            let a: CGFloat = 2.2
            let y = (cosh(a * u) - 1) / (cosh(a) - 1)             // 0 at top, 1 at feet
            let pt = CGPoint(x: x + u * half, y: g - h + y * h)
            if i == 0 { arch.move(to: pt) } else { arch.addLine(to: pt) }
        }
        d.path.addPath(arch.strokedPath(StrokeStyle(lineWidth: 1.8, lineCap: .butt, lineJoin: .round)))
    }

    // MARK: Chicago

    static func willis(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.box(x, g, w: 16, h: 30)
        d.box(x - 2.5, g, w: 11, h: 38)
        d.box(x + 1.5, g, w: 8, h: 46)
        d.spire(x - 0.6, from: g - 46, length: 10)
        d.spire(x + 3.6, from: g - 46, length: 8)
    }

    static func hancock(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 6, y: g + 1), .init(x: x - 3.5, y: g - 38), .init(x: x + 3.5, y: g - 38), .init(x: x + 6, y: g + 1)])
        d.bodies.append(CGRect(x: x - 4.5, y: g - 36, width: 9, height: 36))
        d.spire(x - 1.6, from: g - 38, length: 9)
        d.spire(x + 1.6, from: g - 38, length: 9)
    }

    static func trump(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.box(x, g, w: 7, h: 26); d.box(x, g, w: 5.5, h: 32); d.box(x, g, w: 4, h: 36)
        d.spire(x, from: g - 36, length: 7)
    }

    static func aon(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.box(x, g, w: 9, h: 34)
    }

    // MARK: New York

    static func empireState(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.box(x, g, w: 16, h: 12); d.box(x, g, w: 11, h: 28); d.box(x, g, w: 7, h: 36); d.box(x, g, w: 4, h: 41, windows: false)
        d.spire(x, from: g - 41, length: 9, width: 1.6)
        d.spire(x, from: g - 50, length: 5, width: 0.6)
    }

    static func oneWTC(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 6.5, y: g + 1), .init(x: x - 2.5, y: g - 46), .init(x: x + 2.5, y: g - 46), .init(x: x + 6.5, y: g + 1)])
        d.bodies.append(CGRect(x: x - 5, y: g - 40, width: 10, height: 40))
        d.spire(x, from: g - 46, length: 14, width: 0.7)
    }

    static func chrysler(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.box(x, g, w: 9, h: 30)
        d.poly([.init(x: x - 4.5, y: g - 29), .init(x: x - 3.6, y: g - 34), .init(x: x - 2.4, y: g - 37.5),
                .init(x: x - 1.2, y: g - 40.5), .init(x: x, y: g - 44), .init(x: x + 1.2, y: g - 40.5),
                .init(x: x + 2.4, y: g - 37.5), .init(x: x + 3.6, y: g - 34), .init(x: x + 4.5, y: g - 29)])
        d.spire(x, from: g - 44, length: 8, width: 0.6)
    }

    // MARK: London

    static func shard(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 8, y: g + 1), .init(x: x - 0.8, y: g - 52), .init(x: x + 0.3, y: g - 48),
                .init(x: x + 1, y: g - 50), .init(x: x + 8, y: g + 1)])
        d.bodies.append(CGRect(x: x - 5, y: g - 30, width: 10, height: 30))
    }

    static func bigBen(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.box(x, g, w: 5, h: 26)
        d.box(x, g, w: 6.4, h: 32, windows: false)
        d.poly([.init(x: x - 3.2, y: g - 32), .init(x: x, y: g - 41), .init(x: x + 3.2, y: g - 32)])
        d.spire(x, from: g - 41, length: 3, width: 0.6)
    }

    static func gherkin(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        var p = Path()
        p.move(to: .init(x: x - 3.5, y: g + 1))
        p.addCurve(to: .init(x: x, y: g - 28), control1: .init(x: x - 6.5, y: g - 12), control2: .init(x: x - 4, y: g - 26))
        p.addCurve(to: .init(x: x + 3.5, y: g + 1), control1: .init(x: x + 4, y: g - 26), control2: .init(x: x + 6.5, y: g - 12))
        p.closeSubpath()
        d.path.addPath(p)
        d.bodies.append(CGRect(x: x - 3.5, y: g - 22, width: 7, height: 22))
    }

    // MARK: Gulf

    static func burjKhalifa(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        let tiers: [(CGFloat, CGFloat)] = [(12, 10), (10, 20), (8, 30), (6.2, 39), (4.6, 46), (3.2, 52), (2, 57)]
        for (i, t) in tiers.enumerated() { d.box(x + (i.isMultiple(of: 2) ? 0 : 0.6), g, w: t.0, h: t.1, windows: i < 4) }
        d.spire(x, from: g - 57, length: 10, width: 0.7)
    }

    static func burjAlArab(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.spire(x + 4, from: g, length: 34, width: 1.4)
        var p = Path()
        p.move(to: .init(x: x + 4, y: g - 32))
        p.addQuadCurve(to: .init(x: x - 6, y: g + 1), control: .init(x: x - 7, y: g - 20))
        p.addLine(to: .init(x: x + 4, y: g + 1))
        p.closeSubpath()
        d.path.addPath(p)
    }

    static func kingdomCentre(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.box(x, g, w: 12, h: 34)
        d.poly([.init(x: x - 6, y: g - 34), .init(x: x - 1.4, y: g - 52), .init(x: x - 1.4, y: g - 46), .init(x: x - 3, y: g - 34)])
        d.poly([.init(x: x + 6, y: g - 34), .init(x: x + 1.4, y: g - 52), .init(x: x + 1.4, y: g - 46), .init(x: x + 3, y: g - 34)])
        d.path.addRect(CGRect(x: x - 2.6, y: g - 45, width: 5.2, height: 1.4))
    }

    static func faisaliah(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 6, y: g + 1), .init(x: x, y: g - 40), .init(x: x + 6, y: g + 1)])
        d.path.addEllipse(in: CGRect(x: x - 2.6, y: g - 32, width: 5.2, height: 5.2))
        d.spire(x, from: g - 40, length: 6, width: 0.6)
    }

    static func clockTower(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat, rng: inout SeededRandom) {
        d.box(x, g, w: 30, h: 14)
        d.box(x, g, w: 12, h: 40)
        d.box(x, g, w: 13.5, h: 50, windows: false)
        d.box(x, g, w: 8, h: 54, windows: false)
        d.spire(x, from: g - 54, length: 8, width: 1.4)
        d.path.addEllipse(in: CGRect(x: x - 1.6, y: g - 65, width: 3.2, height: 3.2))
        for dx in [-30.0, -22, 22, 30] as [CGFloat] {
            Skyline.minaret(&d.path, x: x + dx, ground: g, height: 30, width: 2.6, rng: &rng)
        }
    }

    // MARK: Others

    static func cnTower(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 2.6, y: g + 1), .init(x: x - 1.1, y: g - 40), .init(x: x + 1.1, y: g - 40), .init(x: x + 2.6, y: g + 1)])
        d.path.addEllipse(in: CGRect(x: x - 4.5, y: g - 43, width: 9, height: 5))
        d.spire(x, from: g - 43, length: 12, width: 1.4)
        d.spire(x, from: g - 55, length: 11, width: 0.6)
    }

    static func spaceNeedle(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 4, y: g + 1), .init(x: x - 0.8, y: g - 30), .init(x: x + 0.8, y: g - 30), .init(x: x + 4, y: g + 1)])
        d.path.addEllipse(in: CGRect(x: x - 7, y: g - 33.5, width: 14, height: 3.4))
        d.path.addEllipse(in: CGRect(x: x - 3, y: g - 36.5, width: 6, height: 3.4))
        d.spire(x, from: g - 36, length: 8, width: 0.6)
    }

    static func transamerica(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 5, y: g + 1), .init(x: x, y: g - 44), .init(x: x + 5, y: g + 1)])
        d.bodies.append(CGRect(x: x - 3, y: g - 22, width: 6, height: 22))
    }

    static func salesforce(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        var p = Path()
        p.move(to: .init(x: x - 4.5, y: g + 1))
        p.addLine(to: .init(x: x - 3.8, y: g - 44))
        p.addQuadCurve(to: .init(x: x + 3.8, y: g - 44), control: .init(x: x, y: g - 52))
        p.addLine(to: .init(x: x + 4.5, y: g + 1))
        p.closeSubpath()
        d.path.addPath(p)
        d.bodies.append(CGRect(x: x - 3.5, y: g - 42, width: 7, height: 42))
    }

    static func petronas(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        for tx in [x - 6, x + 6] {
            d.box(tx, g, w: 7, h: 30); d.box(tx, g, w: 5.6, h: 38); d.box(tx, g, w: 4.2, h: 44, windows: false)
            d.box(tx, g, w: 2.6, h: 48, windows: false)
            d.spire(tx, from: g - 48, length: 10, width: 0.7)
        }
        d.path.addRect(CGRect(x: x - 3, y: g - 24, width: 6, height: 1.6))
    }

    static func blueMosque(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat, rng: inout SeededRandom) {
        d.box(x, g, w: 44, h: 10, windows: false)
        Skyline.dome(&d.path, cx: x - 12, base: g - 10, r: 5)
        Skyline.dome(&d.path, cx: x + 12, base: g - 10, r: 5)
        d.box(x, g, w: 18, h: 15, windows: false)
        Skyline.dome(&d.path, cx: x, base: g - 15, r: 9)
        d.spire(x, from: g - 24, length: 4, width: 0.7)
        for dx in [-28.0, -22, 22, 28] as [CGFloat] {
            Skyline.minaret(&d.path, x: x + dx, ground: g, height: 38, width: 2.4, rng: &rng)
        }
    }

    static func galata(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.box(x, g, w: 6, h: 24)
        d.poly([.init(x: x - 3.6, y: g - 24), .init(x: x, y: g - 33), .init(x: x + 3.6, y: g - 24)])
    }

    static func cairoTower(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 2.4, y: g + 1), .init(x: x - 1.6, y: g - 38), .init(x: x + 1.6, y: g - 38), .init(x: x + 2.4, y: g + 1)])
        d.poly([.init(x: x - 1.6, y: g - 36), .init(x: x - 3.6, y: g - 42), .init(x: x + 3.6, y: g - 42), .init(x: x + 1.6, y: g - 36)])
        d.spire(x, from: g - 42, length: 6, width: 0.6)
    }

    static func citadelMosque(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat, rng: inout SeededRandom) {
        d.box(x, g, w: 26, h: 12, windows: false)
        d.box(x, g, w: 12, h: 16, windows: false)
        Skyline.dome(&d.path, cx: x, base: g - 16, r: 7)
        Skyline.dome(&d.path, cx: x - 9, base: g - 12, r: 3.6)
        Skyline.dome(&d.path, cx: x + 9, base: g - 12, r: 3.6)
        // Very slender "pencil" minarets.
        d.box(x - 15, g, w: 1.8, h: 40, windows: false)
        d.poly([.init(x: x - 16, y: g - 40), .init(x: x - 15, y: g - 46), .init(x: x - 14, y: g - 40)])
        d.box(x + 15, g, w: 1.8, h: 40, windows: false)
        d.poly([.init(x: x + 14, y: g - 40), .init(x: x + 15, y: g - 46), .init(x: x + 16, y: g - 40)])
    }
}
