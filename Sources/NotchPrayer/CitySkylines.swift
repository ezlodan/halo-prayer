import SwiftUI

/// Recognisable, simplified skylines for well-known cities. Each landmark is a few flat
/// shapes, enough to read at notch size. Anywhere else gets a generated skyline.
enum City: String, CaseIterable {
    case chicago, newYork, london, paris, dubai, toronto, seattle, sanFrancisco
    case kualaLumpur, makkah, madinah, istanbul, cairo, riyadh, stLouis

    var center: (lat: Double, lon: Double) {
        switch self {
        case .chicago: (41.88, -87.63)
        case .newYork: (40.75, -73.99)
        case .london: (51.51, -0.12)
        case .paris: (48.86, 2.35)
        case .dubai: (25.20, 55.27)
        case .toronto: (43.65, -79.38)
        case .seattle: (47.61, -122.33)
        case .sanFrancisco: (37.77, -122.42)
        case .kualaLumpur: (3.15, 101.71)
        case .makkah: (21.42, 39.83)
        case .madinah: (24.47, 39.61)
        case .istanbul: (41.01, 28.98)
        case .cairo: (30.04, 31.24)
        case .riyadh: (24.71, 46.68)
        case .stLouis: (38.63, -90.20)
        }
    }

    /// The metro area the coordinates fall in (about 70 km), so suburbs get their city.
    static func near(latitude: Double, longitude: Double) -> City? {
        var best: (City, Double)?
        for c in allCases {
            let dLat = latitude - c.center.lat
            let dLon = (longitude - c.center.lon) * cos(latitude * .pi / 180)
            let km = 111 * (dLat * dLat + dLon * dLon).squareRoot()
            if km < 70, km < (best?.1 ?? .infinity) { best = (c, km) }
        }
        return best?.0
    }
}

/// Silhouette plus the rectangles where windows may light up at night.
struct SkylineDrawing {
    var path = Path()
    var bodies: [CGRect] = []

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
    static func build(city: City?, rng: inout SeededRandom, width w: CGFloat, ground g: CGFloat) -> SkylineDrawing {
        var d = SkylineDrawing()
        var sink: [CGPoint] = []
        // Filler first so landmarks sit in front of a believable city.
        let dense = city.map { [.chicago, .newYork, .dubai, .toronto, .sanFrancisco, .kualaLumpur].contains($0) } ?? true
        filler(&d, rng: &rng, width: w, ground: g, dense: dense, centre: w * 0.5)

        switch city {
        case .chicago:
            willis(&d, w * 0.48, g); hancock(&d, w * 0.62, g); trump(&d, w * 0.55, g); aon(&d, w * 0.4, g)
        case .newYork:
            empireState(&d, w * 0.5, g); oneWTC(&d, w * 0.3, g); chrysler(&d, w * 0.62, g)
        case .london:
            shard(&d, w * 0.58, g); bigBen(&d, w * 0.36, g); gherkin(&d, w * 0.68, g)
        case .paris:
            eiffel(&d, w * 0.5, g)
        case .dubai:
            burjKhalifa(&d, w * 0.5, g); burjAlArab(&d, w * 0.2, g)
        case .toronto:
            cnTower(&d, w * 0.45, g)
        case .seattle:
            spaceNeedle(&d, w * 0.4, g)
        case .sanFrancisco:
            transamerica(&d, w * 0.45, g); salesforce(&d, w * 0.56, g)
        case .kualaLumpur:
            petronas(&d, w * 0.5, g)
        case .makkah:
            clockTower(&d, w * 0.5, g, rng: &rng)
        case .madinah:
            Skyline.mosque(&d.path, cx: w * 0.5, ground: g, scale: 1.3, rng: &rng, lights: &sink)
            Skyline.minaret(&d.path, x: w * 0.3, ground: g, height: 40, width: 3.4, rng: &rng)
            Skyline.minaret(&d.path, x: w * 0.7, ground: g, height: 40, width: 3.4, rng: &rng)
        case .istanbul:
            blueMosque(&d, w * 0.5, g, rng: &rng); galata(&d, w * 0.22, g)
        case .cairo:
            cairoTower(&d, w * 0.3, g); citadelMosque(&d, w * 0.6, g, rng: &rng)
        case .riyadh:
            kingdomCentre(&d, w * 0.45, g); faisaliah(&d, w * 0.6, g)
        case .stLouis:
            gatewayArch(&d, w * 0.5, g)
        case nil:
            // Somewhere else: a generated mosque that changes daily, in the middle of the city.
            Skyline.mosque(&d.path, cx: w * CGFloat(rng.range(0.4, 0.6)), ground: g,
                           scale: CGFloat(rng.range(0.85, 1.05)), rng: &rng, lights: &sink)
        }

        // Every city has its mosques: one placed away from the landmarks, and a lone minaret
        // on the other side. Cities whose landmarks are already mosques skip this.
        let mosqueCities: [City] = [.makkah, .madinah, .istanbul, .cairo]
        if !(city.map { mosqueCities.contains($0) } ?? false) {
            let left = rng.chance(0.5)
            let mx = w * CGFloat(left ? rng.range(0.12, 0.2) : rng.range(0.8, 0.88))
            Skyline.mosque(&d.path, cx: mx, ground: g, scale: CGFloat(rng.range(0.6, 0.75)), rng: &rng, lights: &sink)
            let tx = w * CGFloat(left ? rng.range(0.84, 0.92) : rng.range(0.08, 0.16))
            Skyline.minaret(&d.path, x: tx, ground: g, height: CGFloat(rng.range(24, 32)), width: 2.6, rng: &rng)
        }
        return d
    }

    /// The far city, lost in haze: narrow towers, the odd dome and minaret. Different daily.
    static func backdrop(rng: inout SeededRandom, width w: CGFloat, ground g: CGFloat) -> SkylineDrawing {
        var d = SkylineDrawing()
        var x: CGFloat = CGFloat(rng.range(0, 6))
        while x < w {
            let bw = CGFloat(rng.range(4, 9))
            let nearness = 1 - min(1, abs(x - w * 0.5) / (w * 0.55))
            let h = CGFloat(rng.range(8, 14 + 26 * nearness))
            if rng.chance(0.15) {
                Skyline.dome(&d.path, cx: x + 5, base: g - CGFloat(rng.range(4, 8)), r: CGFloat(rng.range(4, 6)))
                d.box(x + 5, g, w: 10, h: 6, windows: false)
                x += 12
                continue
            }
            if rng.chance(0.08) {
                Skyline.minaret(&d.path, x: x + 1.5, ground: g, height: CGFloat(rng.range(20, 30)), width: 2, rng: &rng)
                x += 5
                continue
            }
            if rng.chance(0.8) { d.box(x + bw / 2, g, w: bw, h: h) }
            x += bw + CGFloat(rng.range(0, 2))
        }
        return d
    }

    /// The near rooftops: low and dark, with a small dome or two. Chicago gets the Bean.
    static func foreground(city: City?, rng: inout SeededRandom, width w: CGFloat, ground g: CGFloat) -> SkylineDrawing {
        var d = SkylineDrawing()
        let beanX: CGFloat? = city == .chicago ? w * 0.42 : nil
        var x: CGFloat = -2
        while x < w + 4 {
            if let bx = beanX, abs(x - bx) < 14 { x += 3; continue }
            let bw = CGFloat(rng.range(8, 20))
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

    private static func gatewayArch(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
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

    // MARK: Filler

    private static func filler(_ d: inout SkylineDrawing, rng: inout SeededRandom, width w: CGFloat,
                               ground g: CGFloat, dense: Bool, centre: CGFloat) {
        var x: CGFloat = CGFloat(rng.range(0, 8))
        while x < w {
            let bw = CGFloat(rng.range(5, 13))
            // Taller towards downtown, lower towards the edges.
            let nearness = 1 - min(1, abs(x - centre) / (w * 0.5))
            let maxH = dense ? 8 + 24 * nearness : 6 + 10 * nearness
            let h = CGFloat(rng.range(4, Double(maxH)))
            if rng.chance(dense ? 0.85 : 0.6) { d.box(x + bw / 2, g, w: bw, h: h) }
            x += bw + CGFloat(rng.range(0, 3))
        }
    }

    // MARK: Chicago

    private static func willis(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.box(x, g, w: 16, h: 30)
        d.box(x - 2.5, g, w: 11, h: 38)
        d.box(x + 1.5, g, w: 8, h: 46)
        d.spire(x - 0.6, from: g - 46, length: 10)
        d.spire(x + 3.6, from: g - 46, length: 8)
    }

    private static func hancock(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 6, y: g + 1), .init(x: x - 3.5, y: g - 38), .init(x: x + 3.5, y: g - 38), .init(x: x + 6, y: g + 1)])
        d.bodies.append(CGRect(x: x - 4.5, y: g - 36, width: 9, height: 36))
        d.spire(x - 1.6, from: g - 38, length: 9)
        d.spire(x + 1.6, from: g - 38, length: 9)
    }

    private static func trump(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.box(x, g, w: 7, h: 26); d.box(x, g, w: 5.5, h: 32); d.box(x, g, w: 4, h: 36)
        d.spire(x, from: g - 36, length: 7)
    }

    private static func aon(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.box(x, g, w: 9, h: 34)
    }

    // MARK: New York

    private static func empireState(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.box(x, g, w: 16, h: 12); d.box(x, g, w: 11, h: 28); d.box(x, g, w: 7, h: 36); d.box(x, g, w: 4, h: 41, windows: false)
        d.spire(x, from: g - 41, length: 9, width: 1.6)
        d.spire(x, from: g - 50, length: 5, width: 0.6)
    }

    private static func oneWTC(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 6.5, y: g + 1), .init(x: x - 2.5, y: g - 46), .init(x: x + 2.5, y: g - 46), .init(x: x + 6.5, y: g + 1)])
        d.bodies.append(CGRect(x: x - 5, y: g - 40, width: 10, height: 40))
        d.spire(x, from: g - 46, length: 14, width: 0.7)
    }

    private static func chrysler(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.box(x, g, w: 9, h: 30)
        d.poly([.init(x: x - 4.5, y: g - 29), .init(x: x - 3.6, y: g - 34), .init(x: x - 2.4, y: g - 37.5),
                .init(x: x - 1.2, y: g - 40.5), .init(x: x, y: g - 44), .init(x: x + 1.2, y: g - 40.5),
                .init(x: x + 2.4, y: g - 37.5), .init(x: x + 3.6, y: g - 34), .init(x: x + 4.5, y: g - 29)])
        d.spire(x, from: g - 44, length: 8, width: 0.6)
    }

    // MARK: London / Paris

    private static func shard(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 8, y: g + 1), .init(x: x - 0.8, y: g - 52), .init(x: x + 0.3, y: g - 48),
                .init(x: x + 1, y: g - 50), .init(x: x + 8, y: g + 1)])
        d.bodies.append(CGRect(x: x - 5, y: g - 30, width: 10, height: 30))
    }

    private static func bigBen(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.box(x, g, w: 5, h: 26)
        d.box(x, g, w: 6.4, h: 32, windows: false)
        d.poly([.init(x: x - 3.2, y: g - 32), .init(x: x, y: g - 41), .init(x: x + 3.2, y: g - 32)])
        d.spire(x, from: g - 41, length: 3, width: 0.6)
    }

    private static func gherkin(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        var p = Path()
        p.move(to: .init(x: x - 3.5, y: g + 1))
        p.addCurve(to: .init(x: x, y: g - 28), control1: .init(x: x - 6.5, y: g - 12), control2: .init(x: x - 4, y: g - 26))
        p.addCurve(to: .init(x: x + 3.5, y: g + 1), control1: .init(x: x + 4, y: g - 26), control2: .init(x: x + 6.5, y: g - 12))
        p.closeSubpath()
        d.path.addPath(p)
        d.bodies.append(CGRect(x: x - 3.5, y: g - 22, width: 7, height: 22))
    }

    private static func eiffel(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 13, y: g + 1), .init(x: x - 9, y: g + 1), .init(x: x - 4, y: g - 14), .init(x: x - 6.5, y: g - 14)])
        d.poly([.init(x: x + 13, y: g + 1), .init(x: x + 9, y: g + 1), .init(x: x + 4, y: g - 14), .init(x: x + 6.5, y: g - 14)])
        d.path.addRect(CGRect(x: x - 7, y: g - 15.5, width: 14, height: 1.8))
        d.poly([.init(x: x - 5, y: g - 14), .init(x: x - 2, y: g - 30), .init(x: x + 2, y: g - 30), .init(x: x + 5, y: g - 14)])
        d.path.addRect(CGRect(x: x - 2.8, y: g - 31, width: 5.6, height: 1.4))
        d.poly([.init(x: x - 1.8, y: g - 30), .init(x: x - 0.5, y: g - 46), .init(x: x + 0.5, y: g - 46), .init(x: x + 1.8, y: g - 30)])
        d.spire(x, from: g - 46, length: 4, width: 0.5)
    }

    // MARK: Gulf

    private static func burjKhalifa(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        let tiers: [(CGFloat, CGFloat)] = [(12, 10), (10, 20), (8, 30), (6.2, 39), (4.6, 46), (3.2, 52), (2, 57)]
        for (i, t) in tiers.enumerated() { d.box(x + (i.isMultiple(of: 2) ? 0 : 0.6), g, w: t.0, h: t.1, windows: i < 4) }
        d.spire(x, from: g - 57, length: 10, width: 0.7)
    }

    private static func burjAlArab(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.spire(x + 4, from: g, length: 34, width: 1.4)
        var p = Path()
        p.move(to: .init(x: x + 4, y: g - 32))
        p.addQuadCurve(to: .init(x: x - 6, y: g + 1), control: .init(x: x - 7, y: g - 20))
        p.addLine(to: .init(x: x + 4, y: g + 1))
        p.closeSubpath()
        d.path.addPath(p)
    }

    private static func kingdomCentre(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.box(x, g, w: 12, h: 34)
        d.poly([.init(x: x - 6, y: g - 34), .init(x: x - 1.4, y: g - 52), .init(x: x - 1.4, y: g - 46), .init(x: x - 3, y: g - 34)])
        d.poly([.init(x: x + 6, y: g - 34), .init(x: x + 1.4, y: g - 52), .init(x: x + 1.4, y: g - 46), .init(x: x + 3, y: g - 34)])
        d.path.addRect(CGRect(x: x - 2.6, y: g - 45, width: 5.2, height: 1.4))
    }

    private static func faisaliah(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 6, y: g + 1), .init(x: x, y: g - 40), .init(x: x + 6, y: g + 1)])
        d.path.addEllipse(in: CGRect(x: x - 2.6, y: g - 32, width: 5.2, height: 5.2))
        d.spire(x, from: g - 40, length: 6, width: 0.6)
    }

    private static func clockTower(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat, rng: inout SeededRandom) {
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

    private static func cnTower(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 2.6, y: g + 1), .init(x: x - 1.1, y: g - 40), .init(x: x + 1.1, y: g - 40), .init(x: x + 2.6, y: g + 1)])
        d.path.addEllipse(in: CGRect(x: x - 4.5, y: g - 43, width: 9, height: 5))
        d.spire(x, from: g - 43, length: 12, width: 1.4)
        d.spire(x, from: g - 55, length: 11, width: 0.6)
    }

    private static func spaceNeedle(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 4, y: g + 1), .init(x: x - 0.8, y: g - 30), .init(x: x + 0.8, y: g - 30), .init(x: x + 4, y: g + 1)])
        d.path.addEllipse(in: CGRect(x: x - 7, y: g - 33.5, width: 14, height: 3.4))
        d.path.addEllipse(in: CGRect(x: x - 3, y: g - 36.5, width: 6, height: 3.4))
        d.spire(x, from: g - 36, length: 8, width: 0.6)
    }

    private static func transamerica(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 5, y: g + 1), .init(x: x, y: g - 44), .init(x: x + 5, y: g + 1)])
        d.bodies.append(CGRect(x: x - 3, y: g - 22, width: 6, height: 22))
    }

    private static func salesforce(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        var p = Path()
        p.move(to: .init(x: x - 4.5, y: g + 1))
        p.addLine(to: .init(x: x - 3.8, y: g - 44))
        p.addQuadCurve(to: .init(x: x + 3.8, y: g - 44), control: .init(x: x, y: g - 52))
        p.addLine(to: .init(x: x + 4.5, y: g + 1))
        p.closeSubpath()
        d.path.addPath(p)
        d.bodies.append(CGRect(x: x - 3.5, y: g - 42, width: 7, height: 42))
    }

    private static func petronas(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        for tx in [x - 6, x + 6] {
            d.box(tx, g, w: 7, h: 30); d.box(tx, g, w: 5.6, h: 38); d.box(tx, g, w: 4.2, h: 44, windows: false)
            d.box(tx, g, w: 2.6, h: 48, windows: false)
            d.spire(tx, from: g - 48, length: 10, width: 0.7)
        }
        d.path.addRect(CGRect(x: x - 3, y: g - 24, width: 6, height: 1.6))
    }

    private static func blueMosque(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat, rng: inout SeededRandom) {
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

    private static func galata(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.box(x, g, w: 6, h: 24)
        d.poly([.init(x: x - 3.6, y: g - 24), .init(x: x, y: g - 33), .init(x: x + 3.6, y: g - 24)])
    }

    private static func cairoTower(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat) {
        d.poly([.init(x: x - 2.4, y: g + 1), .init(x: x - 1.6, y: g - 38), .init(x: x + 1.6, y: g - 38), .init(x: x + 2.4, y: g + 1)])
        d.poly([.init(x: x - 1.6, y: g - 36), .init(x: x - 3.6, y: g - 42), .init(x: x + 3.6, y: g - 42), .init(x: x + 1.6, y: g - 36)])
        d.spire(x, from: g - 42, length: 6, width: 0.6)
    }

    private static func citadelMosque(_ d: inout SkylineDrawing, _ x: CGFloat, _ g: CGFloat, rng: inout SeededRandom) {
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
