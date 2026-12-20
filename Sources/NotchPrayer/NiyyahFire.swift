import SwiftUI

/// The light in the held card: a smooth, glowing liquid, deep orange and warm at its
/// surface. It pours in from the left, rolls gently and clings to the sides.
enum Molten {
    /// The surface's height from the card's top at `x`, for a card filled to `level`.
    static func surface(_ x: CGFloat, _ size: CGSize, level: Double, time: Double) -> CGFloat {
        let u = Double(x / max(1, size.width))
        // Alive in the middle of the fill, calm when nearly empty or full.
        let swell = sin(.pi * min(1, max(0, level)))
        let wave: Double = 2.6 * sin(u * 5.5 - time * 1.3) + 1.1 * sin(u * 9 + time * 0.9 + 1)
        // It arrives from the left, so it stands higher there until it has spread.
        let lean: Double = (0.5 - u) * 30 * swell * (1 - level)
        // The meniscus: it climbs a little where it touches the sides.
        let edge = Double(min(x, size.width - x)), cling: Double = 4 * exp(-edge / 7) * min(1, level * 6)
        let depth: Double = level * (Double(size.height) + 10)
        let roll: Double = wave * (0.25 + 0.75 * swell) * min(1, level * 5)
        return size.height + 3 - CGFloat(depth + roll + lean + cling)
    }

    struct Body: Shape {
        let level: Double, time: Double
        func path(in r: CGRect) -> Path {
            var p = Molten.line(r.size, level: level, time: time)
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY + 4))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY + 4))
            p.closeSubpath()
            return p
        }
    }

    static func line(_ size: CGSize, level: Double, time: Double) -> Path {
        var p = Path()
        for x in stride(from: CGFloat(0), through: size.width + 4, by: 4) {
            let pt = CGPoint(x: min(x, size.width), y: surface(min(x, size.width), size, level: level, time: time))
            if x == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }

    static func draw(_ ctx: inout GraphicsContext, _ size: CGSize, level: Double, time: Double) {
        let body = Body(level: level, time: time).path(in: CGRect(origin: .zero, size: size))
        let line = line(size, level: level, time: time)
        let top = max(-4, surface(size.width / 2, size, level: level, time: time))
        // Its glow on the card above it.
        ctx.drawLayer { c in
            c.addFilter(.blur(radius: 10))
            c.opacity = 0.7
            c.fill(body, with: .color(Color(hex: 0xFF8226)))
        }
        // One smooth fall of colour, lit from within: warm at the surface, deep orange below.
        ctx.fill(body, with: .linearGradient(
            Gradient(stops: [.init(color: Color(hex: 0xFFB347), location: 0), .init(color: Color(hex: 0xFF9430), location: 0.3),
                             .init(color: Color(hex: 0xFF7A1A), location: 0.66), .init(color: Color(hex: 0xF56A18), location: 1)]),
            startPoint: CGPoint(x: 0, y: top - 3), endPoint: CGPoint(x: 0, y: max(top + 20, size.height))))
        // The surface: a soft, bright edge.
        ctx.clip(to: body)
        ctx.drawLayer { c in
            c.addFilter(.blur(radius: 4))
            c.stroke(line, with: .color(Color(hex: 0xFFC978).opacity(0.9)), lineWidth: 6)
        }
        ctx.stroke(line, with: .color(Color(hex: 0xFFE3B0).opacity(0.7)), lineWidth: 1)
    }
}

/// Fire over the open view while an intention is held: soft heat wavers off the liquid, a few embers
/// rise and curl from it, and more drift in from the edges to the cursor. When it catches, they all
/// rush into the niyyah's bar. Drawn only during the hold and the burst.
struct Motes: View {
    @EnvironmentObject var niyyah: NiyyahModel

    var body: some View {
        let active = niyyah.level > 0 && niyyah.session == nil && niyyah.finished == nil || niyyah.burstAt != nil
        GeometryReader { g in
            // Only the fire itself follows the 60 Hz pointer, so nothing re-renders while it's out.
            if active { MotesFire(origin: g.frame(in: .named("canvas")).origin) }
        }
        .allowsHitTesting(false)
    }
}

private struct MotesFire: View {
    @EnvironmentObject var niyyah: NiyyahModel
    @EnvironmentObject var pointer: PointerModel
    let origin: CGPoint

    private struct Mote { let edge: CGPoint; let from, size, sway, along, phase: Double }
    private static let motes: [Mote] = {
        var r = SeededRandom(seed: 11)
        return (0..<84).map { i in
            let side = i % 3, u = r.next()
            // From the left, the right and the bottom: the top is the notch.
            let edge = side == 0 ? CGPoint(x: -0.02, y: 0.2 + 0.8 * u) : side == 1 ? CGPoint(x: 1.02, y: 0.2 + 0.8 * u)
                : CGPoint(x: u, y: 1.02)
            return Mote(edge: edge, from: r.next() * 0.8, size: 0.9 + 1.5 * r.next(), sway: r.next() * 2 - 1,
                        along: r.next(), phase: r.next() * 2 * .pi)
        }
    }()

    var body: some View {
        TimelineView(.animation) { tl in
                    Canvas { ctx, size in
                        // At the cursor, or the card's middle if it isn't over the notch.
                        let card = niyyah.cardFrame.offsetBy(dx: -origin.x, dy: -origin.y)
                        let cursor = pointer.location.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) }
                            .flatMap { CGRect(origin: .zero, size: size).contains($0) ? $0 : nil }
                            ?? CGPoint(x: card.midX, y: card.midY)
                        let time = tl.date.timeIntervalSinceReferenceDate
                        let burst = niyyah.burstAt.map { tl.date.timeIntervalSince($0) }
                        flames(&ctx, card: card, time: time, burst: burst)
                        ctx.blendMode = .plusLighter
                        embers(&ctx, card: card, time: time, burst: burst)
                        gathering(&ctx, size, cursor: cursor, bar: niyyah.barFrame.offsetBy(dx: -origin.x, dy: -origin.y),
                                  time: time, burst: burst)
                    }
                }
    }

    /// Cooling colour: white-hot, yellow, orange, then a dull red.
    private static func fire(_ heat: Double) -> Color {
        let stops = [RGB(0xA83A10), RGB(0xEE5F18), RGB(0xFF8426), RGB(0xFFBE58), RGB(0xFFEFC4)]
        let x = min(0.999, max(0, heat)) * Double(stops.count - 1), i = Int(x)
        return stops[i].mix(stops[i + 1], x - Double(i)).color
    }

    /// The turning air: a smooth sideways push that changes with height and time.
    private static func curl(_ y: Double, _ t: Double, _ phase: Double) -> Double {
        let a: Double = sin(y * 0.045 + t * 1.9 + phase) * 0.6
        let b: Double = sin(y * 0.1 - t * 2.7 + phase * 2.3) * 0.3
        let c: Double = sin(y * 0.021 + t * 0.8 + phase) * 0.5
        return a + b + c
    }

    private func strength(_ burst: Double?) -> Double {
        burst.map { max(0, 1 - $0 / 0.9) } ?? niyyah.level
    }

    /// The heat off the lava once it nears the card's top: soft flames blurred into one
    /// wavering glow (lower down they'd cover the words).
    private func flames(_ ctx: inout GraphicsContext, card: CGRect, time: Double, burst: Double?) {
        let p = min(1, max(0, (strength(burst) - 0.45) / 0.5)), power = p * p * (3 - 2 * p)
        guard power > 0.02 else { return }
        let width = Double(card.width), count = 22
        ctx.drawLayer { c in
            c.addFilter(.blur(radius: 8))
            for (i, m) in Self.motes.prefix(count).enumerated() {
                let x = (Double(i) + 0.5 + 0.5 * m.sway) / Double(count) * width
                let beat = sin(time * (1.7 + 1.2 * m.along) + m.phase)
                let tall = (16 + 34 * power * (0.4 + 0.6 * m.along)) * (1 + 0.22 * beat)
                let foot = Double(card.minY) + max(0, Double(Molten.surface(x, card.size, level: niyyah.level, time: time))) + 4
                let lean = Self.curl(foot - tall, time, m.phase) * 6
                let cx = Double(card.minX) + x, half = 15.0
                var flame = Path()
                flame.move(to: CGPoint(x: cx - half, y: foot))
                flame.addQuadCurve(to: CGPoint(x: cx + lean, y: foot - tall), control: CGPoint(x: cx - half * 0.7, y: foot - tall * 0.5))
                flame.addQuadCurve(to: CGPoint(x: cx + half, y: foot), control: CGPoint(x: cx + half * 0.7, y: foot - tall * 0.5))
                flame.closeSubpath()
                c.fill(flame, with: .linearGradient(
                    Gradient(colors: [Self.fire(0.55).opacity(0.5 * power), Self.fire(0.3).opacity(0)]),
                    startPoint: CGPoint(x: 0, y: foot), endPoint: CGPoint(x: 0, y: foot - tall)))
            }
        }
    }

    /// Sparks off the surface: they rise fast, curl, flicker, cool and go out.
    private func embers(_ ctx: inout GraphicsContext, card: CGRect, time: Double, burst: Double?) {
        let power = strength(burst)
        for m in Self.motes.prefix(Int(26 * min(1, power * 1.3))) {
            let life = 1.1 + 1.1 * m.along
            let turn = time / life + m.phase
            let p = turn - floor(turn)
            // A new place each time round.
            let x = (m.from * 1.25 + floor(turn) * 0.618).truncatingRemainder(dividingBy: 1) * Double(card.width)
            let base = Double(card.minY + max(0, Molten.surface(x, card.size, level: niyyah.level, time: time)))
            let climb = (60 + 110 * m.along) * (0.5 + 0.5 * power)
            func at(_ q: Double) -> CGPoint {
                let y = base - climb * (1 - pow(1 - q, 1.6))
                return CGPoint(x: Double(card.minX) + x + Self.curl(y, time, m.phase) * 20 * q + m.sway * 12 * q, y: y)
            }
            let flicker = 0.85 + 0.15 * sin(time * (6 + 4 * m.along) + m.phase * 5)
            spark(&ctx, trail: (0..<6).map { at(max(0, p - 0.018 * Double($0))) }, size: m.size * (1 - 0.5 * p),
                  heat: 0.72 - 0.62 * p, alpha: min(1, p * 12) * pow(1 - p, 0.8) * flicker * min(1, power * 2))

        }
    }

    /// The embers that answer the hold: in from the edges to the cursor, then up into the bar.
    private func gathering(_ ctx: inout GraphicsContext, _ size: CGSize, cursor: CGPoint, bar: CGRect, time: Double, burst: Double?) {
        for m in Self.motes.prefix(48) {
            let flicker = 0.85 + 0.15 * sin(time * (5 + 4 * m.along) + m.phase * 3)
            if let burst {
                func at(_ b: Double) -> CGPoint {
                    let q = min(1, max(0, (b - m.from * 0.3) / 0.85))
                    let e = q * q * (3 - 2 * q), target = CGPoint(x: bar.minX + bar.width * m.along, y: bar.midY)
                    let y = cursor.y + (target.y - cursor.y) * e
                    let loose = sin(.pi * e)
                    return CGPoint(x: cursor.x + (target.x - cursor.x) * pow(e, 0.8) + loose * (46 * m.sway + 14 * Self.curl(y, time, m.phase)), y: y)
                }
                let fade = burst < 0.95 ? 1 : max(0, 1 - (burst - 0.95) / 0.55)
                spark(&ctx, trail: (0..<6).map { at(burst - 0.016 * Double($0)) }, size: m.size, heat: 0.62, alpha: fade * flicker)
            } else {
                // Later ones travel faster, so the stream quickens toward the end.
                let travel = 0.46 - 0.28 * m.from
                func at(_ h: Double) -> CGPoint {
                    let q = min(1, max(0, (h - m.from) / travel)), e = q * q * (3 - 2 * q)
                    let start = CGPoint(x: m.edge.x * size.width, y: m.edge.y * size.height)
                    let dx = cursor.x - start.x, dy = cursor.y - start.y, loose = sin(.pi * e)
                    let y = start.y + dy * e - loose * 26 + dx * 0.2 * m.sway * loose
                    return CGPoint(x: start.x + dx * e - dy * 0.45 * m.sway * loose + loose * 18 * Self.curl(y, time, m.phase), y: y)
                }
                let q = min(1, max(0, (niyyah.level - m.from) / travel))
                guard q > 0 else { continue }
                // Each one is taken up by the light at the cursor as it arrives.
                spark(&ctx, trail: (0..<6).map { at(niyyah.level - 0.007 * Double($0)) }, size: m.size, heat: 0.25 + 0.42 * q,
                      alpha: min(1, q * 5) * (1 - pow(q, 5)) * flicker)
            }
        }
    }

    /// One ember: a soft halo, a tail that bends along the way it came, and a hot core.
    private func spark(_ ctx: inout GraphicsContext, trail: [CGPoint], size s: Double, heat: Double, alpha: Double) {
        guard alpha > 0.02, let p = trail.first else { return }
        let color = Self.fire(heat), r = s * 4.5, alpha = alpha * 0.8
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                 with: .radialGradient(Gradient(colors: [color.opacity(0.45 * alpha), color.opacity(0)]), center: p, startRadius: 0, endRadius: r))
        var tail = Path()
        tail.addLines(trail)
        ctx.stroke(tail, with: .linearGradient(Gradient(colors: [color.opacity(0.5 * alpha), color.opacity(0)]), startPoint: p, endPoint: trail.last!),
                   style: StrokeStyle(lineWidth: s * 0.7, lineCap: .round, lineJoin: .round))
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)),
                 with: .color(Self.fire(min(1, heat + 0.22)).opacity(alpha)))
    }
}
