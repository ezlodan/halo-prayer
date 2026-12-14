import SwiftUI

/// The sky behind every tab but Today: a plain night full of stars, black overhead and holding
/// the current prayer's own colour, very dim, low down. On Qibla the stars turn as you turn, and
/// the glass there and in the tasbih bends them.
struct StarSky: View {
    let palette: Palette
    var t = 0.0
    var heading = 0.0

    private struct Star { let angle, far, size, light, speed, phase: Double }
    private static let stars: [Star] = {
        var rng = SeededRandom(seed: 41)
        return (0..<520).map { _ in
            let big = rng.next()
            return Star(angle: rng.next() * 2 * .pi, far: rng.next().squareRoot(), size: 0.8 + 1.5 * pow(big, 5),
                        light: 0.2 + 0.75 * big * big, speed: 0.5 + 1.4 * rng.next(), phase: rng.next() * 6.3)
        }
    }()

    var body: some View {
        let low = palette.skyTop.mix(palette.skyBottom, 0.5)
        Canvas { ctx, size in
            let black = RGB(0x000000)
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(stops: [.init(color: .black, location: 0),
                                 .init(color: black.mix(low, 0.16).color, location: 0.5),
                                 .init(color: black.mix(low, 0.42).color, location: 1)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            let centre = CGPoint(x: size.width / 2, y: size.height * 0.42)
            let spin = -heading * .pi / 180, span = hypot(size.width, size.height) * 0.62
            for s in Self.stars {
                let a = s.angle + spin, d = s.far * span
                let p = CGPoint(x: centre.x + cos(a) * d, y: centre.y + sin(a) * d)
                guard p.x > -3, p.x < size.width + 3, p.y > -3, p.y < size.height + 3 else { continue }
                let light = s.light * (0.72 + 0.28 * sin(t * s.speed + s.phase))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - s.size / 2, y: p.y - s.size / 2, width: s.size, height: s.size)),
                         with: .color(.white.opacity(light)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The sky as a whole screen's background, twinkling slowly, in the colour of the prayer it is.
struct HaloSky: View {
    @EnvironmentObject var store: PhoneStore
    var body: some View {
        let palette = store.steadyPalette
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { tl in
            StarSky(palette: palette, t: tl.date.timeIntervalSinceReferenceDate)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
