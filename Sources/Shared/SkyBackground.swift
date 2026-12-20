import SwiftUI

/// Maps times of day onto a sun-path curve, centred on Dhuhr (solar noon).
struct SunPath {
    let size: CGSize
    let noon: Date
    let horizonY: CGFloat
    private let amp: CGFloat
    private let v0: Double

    static let day: TimeInterval = 86_400
    static let horizonRatio: CGFloat = 0.64

    static func fraction(_ date: Date, noon: Date) -> Double {
        let f = date.timeIntervalSince(noon) / day + 0.5
        return f - floor(f)
    }

    static func date(fraction f: Double, noon: Date) -> Date {
        noon.addingTimeInterval((f - 0.5) * day)
    }

    init(size: CGSize, schedule: DaySchedule) {
        self.size = size
        noon = schedule[.dhuhr]
        horizonY = size.height * Self.horizonRatio
        v0 = cos(2 * .pi * schedule[.sunrise].timeIntervalSince(noon) / Self.day)
        let top: CGFloat = 16, bottom: CGFloat = 8
        amp = min((horizonY - top) / CGFloat(max(0.05, 1 - v0)),
                  (size.height - bottom - horizonY) / CGFloat(max(0.05, 1 + v0)))
    }

    func fraction(_ date: Date) -> Double { Self.fraction(date, noon: noon) }

    func point(fraction f: Double) -> CGPoint {
        let v = cos(2 * .pi * (f - 0.5))
        return CGPoint(x: size.width * f, y: horizonY - CGFloat(v - v0) * amp)
    }

    func point(_ date: Date) -> CGPoint { point(fraction: fraction(date)) }

    func curve(from a: Double = 0, to b: Double = 1, steps: Int = 160) -> Path {
        var p = Path()
        for i in 0...steps {
            let f = a + (b - a) * Double(i) / Double(steps)
            let pt = point(fraction: f)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }
}

// MARK: - Background

/// Sky for the open notch: black at the notch blending into the time-of-day gradient, with a
/// dark scrim behind the text and stars at night.
struct SkyBackground: View {
    let palette: Palette
    let notchHeight: CGFloat
    let reduceTransparency: Bool
    let highContrast: Bool
    /// Widgets are still pictures: no twinkling.
    var still = false

    var body: some View {
        GeometryReader { g in
            let start = min(0.4, (notchHeight * 0.9) / max(1, g.size.height))
            ZStack(alignment: .top) {
                LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: palette.top, location: start + 0.18),
                    .init(color: palette.bottom, location: 0.72),
                ], startPoint: .top, endPoint: .bottom)

                RadialGradient(colors: [palette.glowColor.opacity(0.18), .clear],
                               center: UnitPoint(x: 0.5, y: 0.7), startRadius: 4, endRadius: g.size.width * 0.55)

                if !reduceTransparency {
                    Stars(amount: palette.stars, still: still)
                }

                // Legibility scrim behind the header text.
                LinearGradient(colors: [.black.opacity(highContrast ? 0.6 : 0.35), .clear],
                               startPoint: .top, endPoint: .center)
            }
        }
    }
}

/// Faint twinkling stars.
struct Stars: View {
    let amount: Double
    var still = false

    private struct Speck { let x: Double; let y: Double; let r: Double; let phase: Double; let speed: Double }

    private static let specks: [Speck] = {
        var rng = SeededRandom(seed: 0x9E3779B97F4A7C15)
        return (0..<44).map { _ in
            Speck(x: rng.next(), y: rng.next(), r: 0.45 + rng.next() * 0.9,
                  phase: rng.next() * .pi * 2, speed: 0.63 + rng.next() * 0.94)
        }
    }()

    var body: some View {
        if amount > 0.01 {
            Group {
                if still {
                    sky(at: 0)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 15.0)) { tl in
                        sky(at: tl.date.timeIntervalSinceReferenceDate)
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func sky(at t: Double) -> some View {
        Canvas { ctx, size in
            for s in Self.specks {
                // A slow twinkle you can see: each star breathes between full and about a
                // third, at its own pace of 4 to 10 seconds, with a faint second beat so none
                // looks mechanical. The brighter stars dip less, so the sky never empties.
                let beat = 0.5 + 0.5 * sin(t * s.speed + s.phase)
                let flicker = 0.5 + 0.5 * sin(t * s.speed * 2.7 + s.phase * 1.3)
                let depth = s.r > 1.1 ? 0.45 : 0.7
                let twinkle = 1 - depth * (0.8 * beat * beat + 0.2 * flicker)
                let rect = CGRect(x: s.x * size.width, y: 0.08 * size.height + s.y * size.height * 0.5,
                                  width: s.r * 2, height: s.r * 2)
                ctx.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.85 * amount * twinkle)))
            }
        }
    }
}

struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) {
        // splitmix64 so neighbouring seeds (consecutive days) give unrelated sequences.
        var z = seed &+ 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        state = z ^ (z >> 31)
    }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
    mutating func chance(_ p: Double) -> Bool { next() < p }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}
