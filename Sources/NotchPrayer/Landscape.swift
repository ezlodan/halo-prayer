import SwiftUI

/// A flat, layered silhouette landscape in the spirit of the Alto inspo: a hazy far ridge,
/// a mid layer with a procedurally generated mosque skyline that changes every day, and
/// near dunes that continue down as ground under the cards.
///
/// `horizon` is the y (in this view) where the scene's horizon line sits.
struct Landscape: View {
    let palette: Palette
    let seed: UInt64
    let horizon: CGFloat
    let city: City?

    var body: some View {
        Canvas { ctx, size in
            var rng = SeededRandom(seed: seed)
            let w = size.width

            // 1. Two far ranges of long, soft hills, lost in the haze: atmospheric depth
            //    instead of noise. Each is a sum of a few slow waves, so the line is calm and
            //    smooth but still different every day.
            let farthest = palette.hills[0].mix(palette.haze, 0.7)
            let far = palette.hills[0].mix(palette.haze, 0.42)
            ctx.fill(softRange(rng: &rng, width: w, height: size.height, base: horizon - 4, lift: 13),
                     with: .linearGradient(Gradient(colors: [farthest.color, palette.haze.color]),
                                           startPoint: CGPoint(x: 0, y: horizon - 18),
                                           endPoint: CGPoint(x: 0, y: horizon + 10)))
            ctx.fill(softRange(rng: &rng, width: w, height: size.height, base: horizon + 1, lift: 8),
                     with: .linearGradient(Gradient(colors: [far.color, far.mix(palette.haze, 0.5).color]),
                                           startPoint: CGPoint(x: 0, y: horizon - 8),
                                           endPoint: CGPoint(x: 0, y: horizon + 14)))

            // 2. Mid layer: gentle hill carrying today's skyline.
            let midColor = palette.hills[1].mix(palette.haze, 0.18).color
            let groundY = horizon + 6
            var mid = Path()
            mid.move(to: CGPoint(x: 0, y: groundY + 4))
            mid.addCurve(to: CGPoint(x: w, y: groundY + 3),
                         control1: CGPoint(x: w * 0.3, y: groundY - 5),
                         control2: CGPoint(x: w * 0.7, y: groundY - 3))
            mid.addLine(to: CGPoint(x: w, y: size.height))
            mid.addLine(to: CGPoint(x: 0, y: size.height))
            mid.closeSubpath()
            ctx.fill(mid, with: .color(midColor))

            let skyline = CitySkyline.build(city: city, rng: &rng, width: w, ground: groundY)
            ctx.fill(skyline.path, with: .color(midColor))

            // Windows light up at night: a sparse, seeded grid on each building.
            let night = min(1, max(0, (palette.stars - 0.15) / 0.6))
            if night > 0 {
                var windows = Path()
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
                ctx.fill(windows, with: .color(Color(hex: 0xFFD08A).opacity(0.85 * night)))
            }

            // 3. Near dunes, then solid ground under the cards.
            let near = palette.hills[2].color
            var dune = Path()
            let duneY = horizon + 22
            dune.move(to: CGPoint(x: 0, y: duneY))
            dune.addCurve(to: CGPoint(x: w * 0.55, y: duneY + 6),
                          control1: CGPoint(x: w * 0.18, y: duneY - 10),
                          control2: CGPoint(x: w * 0.36, y: duneY + 10))
            dune.addCurve(to: CGPoint(x: w, y: duneY - 4),
                          control1: CGPoint(x: w * 0.75, y: duneY + 2),
                          control2: CGPoint(x: w * 0.9, y: duneY - 12))
            dune.addLine(to: CGPoint(x: w, y: size.height))
            dune.addLine(to: CGPoint(x: 0, y: size.height))
            dune.closeSubpath()
            ctx.fill(dune, with: .linearGradient(Gradient(colors: [near, palette.hills[3].color]),
                                                  startPoint: CGPoint(x: 0, y: duneY - 10),
                                                  endPoint: CGPoint(x: 0, y: size.height)))
        }
        .allowsHitTesting(false)
    }

    /// A smooth hill line: three slow sine waves with seeded phases, sampled finely.
    private func softRange(rng: inout SeededRandom, width w: CGFloat, height h: CGFloat,
                           base: CGFloat, lift: CGFloat) -> Path {
        let waves: [(len: Double, amp: Double, phase: Double)] = [
            (Double(w) * rng.range(0.9, 1.4), 0.55, rng.range(0, 6.28)),
            (Double(w) * rng.range(0.4, 0.6), 0.3, rng.range(0, 6.28)),
            (Double(w) * rng.range(0.18, 0.26), 0.15, rng.range(0, 6.28)),
        ]
        var p = Path()
        p.move(to: CGPoint(x: 0, y: h))
        var x: CGFloat = 0
        while x <= w + 4 {
            var v = 0.0
            for wave in waves { v += wave.amp * (0.5 + 0.5 * sin(Double(x) / wave.len * 2 * .pi + wave.phase)) }
            p.addLine(to: CGPoint(x: x, y: base - lift * CGFloat(v)))
            x += 3
        }
        p.addLine(to: CGPoint(x: w + 4, y: h))
        p.closeSubpath()
        return p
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
        if rng.chance(0.5) { onion(&p, cx: cx, base: drumTop, r: r) } else { dome(&p, cx: cx, base: drumTop, r: r) }
        // Finial.
        let tip = drumTop - r * 1.25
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
