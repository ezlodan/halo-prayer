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

/// The sun path over a small procedural landscape: horizon, dashed arc, one sun that
/// becomes the moon below the horizon.
struct SkyScene: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var state: NotchState
    @EnvironmentObject var scrub: ScrubModel
    @Environment(\.colorSchemeContrast) private var contrast

    let schedule: DaySchedule
    let palette: Palette
    /// How far the ground should continue below the scene (under the cards).
    var groundBelow: CGFloat = 90
    /// Experimental style: let the ground fade out so the glass below shows through.
    var glassFade = false
    @ViewState private var labelWidth: CGFloat = 100

    var body: some View {
        let t = scrub.time ?? store.now
        GeometryReader { geo in
            let path = SunPath(size: geo.size, schedule: schedule)
            let sun = path.point(t)
            let above = sun.y < path.horizonY
            let high = contrast == .increased
            let rise: CGFloat = 62   // headroom so tall landmarks aren't cut off

            ZStack(alignment: .topLeading) {
                Landscape(palette: palette, seed: daySeed, horizon: rise, city: store.city,
                          orbX: sun.x + 20, orbAbove: above, waterfront: state.waterfront)
                    .frame(width: geo.size.width + 40, height: rise + (geo.size.height - path.horizonY) + groundBelow)
                    .mask(LinearGradient(stops: glassFade
                                         ? [.init(color: .white, location: 0), .init(color: .white, location: 0.36),
                                            .init(color: .white.opacity(0.35), location: 0.46),
                                            .init(color: .clear, location: 0.56)]
                                         : [.init(color: .white, location: 0), .init(color: .white, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    .offset(x: -20, y: path.horizonY - rise)

                PathLines(path: path, schedule: schedule, accent: palette.accentColor, highContrast: high)

                // Sun and moon hand over continuously around the horizon instead of swapping
                // views (the swap faded both out at once, so the orb went see-through).
                let rise = smoothstep(-5, 5, path.horizonY - sun.y)   // 0 = moon, 1 = sun
                // Hairline from the horizon down to the moon.
                if rise < 1 {
                    Rectangle()
                        .fill(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.05)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 1, height: max(0, sun.y - path.horizonY))
                        .position(x: sun.x, y: (sun.y + path.horizonY) / 2)
                        .opacity(1 - rise)
                }

                // Kept fully inside the window, however wide the label gets (e.g. "LAST THIRD · 3:41 AM").
                let half = labelWidth / 2 + 2
                SunLabel(text: label(t), snapped: scrub.snapped != nil, visible: scrub.isActive)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { labelWidth = $0 }
                    .position(x: min(max(sun.x, half), max(half, geo.size.width - half)), y: max(9, sun.y - 19))

                CelestialOrb(rise: rise, palette: palette, moonPhase: MoonPhase.fraction(at: t),
                             grabbed: scrub.isActive, snapped: scrub.snapped != nil)
                    .position(sun)
            }
            .onAppear { scrub.sceneFrame = geo.frame(in: .named("canvas")) }
            .onChange(of: geo.frame(in: .named("canvas"))) { _, f in scrub.sceneFrame = f }
        }
    }

    private var daySeed: UInt64 {
        UInt64(max(0, Int(schedule.day.timeIntervalSince1970 / 86_400)))
    }

    private func label(_ t: Date) -> String {
        if let m = scrub.snapped {
            let title = m == .lastThird ? "Last third" : m.title
            return "\(title) · \(store.timeString(t))"
        }
        return store.timeString(t)
    }
}

/// Horizon line, dashed arc and a subtle band for the last third of the night.
struct PathLines: View {
    let path: SunPath
    let schedule: DaySchedule
    let accent: Color
    let highContrast: Bool

    var body: some View {
        Canvas { ctx, size in
            let lineAlpha = highContrast ? 0.9 : 0.42
            var horizon = Path()
            horizon.move(to: CGPoint(x: 0, y: path.horizonY))
            horizon.addLine(to: CGPoint(x: size.width, y: path.horizonY))
            ctx.stroke(horizon, with: .color(.white.opacity(lineAlpha * 0.8)), lineWidth: 0.75)

            // A faint, solid arc: brighter in the sky, dimmer below the horizon.
            let line = StrokeStyle(lineWidth: highContrast ? 1.4 : 1, lineCap: .round)
            let full = path.curve()
            ctx.drawLayer { above in
                above.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: path.horizonY)))
                above.stroke(full, with: .color(.white.opacity(highContrast ? 0.9 : 0.38)), style: line)
            }
            ctx.drawLayer { below in
                below.clip(to: Path(CGRect(x: 0, y: path.horizonY, width: size.width, height: size.height)))
                below.stroke(full, with: .color(.white.opacity(highContrast ? 0.6 : 0.2)), style: line)
            }

            if let lt = schedule.time(.lastThird) {
                let a = path.fraction(lt), b = path.fraction(schedule[.fajr])
                let spans: [(Double, Double)] = a < b ? [(a, b)] : [(a, 1), (0, b)]
                for (s, e) in spans {
                    ctx.stroke(path.curve(from: s, to: e, steps: 40),
                               with: .color(accent.opacity(highContrast ? 1 : 0.55)),
                               style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }
            }

            // Midnight: a small faint tick across the arc (Isha's preferred time ends here).
            if let m = schedule.midnight {
                let pt = path.point(m)
                var mt = Path()
                mt.move(to: CGPoint(x: pt.x, y: pt.y - 3))
                mt.addLine(to: CGPoint(x: pt.x, y: pt.y + 3))
                ctx.stroke(mt, with: .color(.white.opacity(highContrast ? 0.9 : 0.4)),
                           style: StrokeStyle(lineWidth: 1, lineCap: .round))
            }

            // Sunrise tick on the horizon.
            let sr = path.point(schedule[.sunrise])
            var tick = Path()
            tick.move(to: CGPoint(x: sr.x, y: path.horizonY - 3.5))
            tick.addLine(to: CGPoint(x: sr.x, y: path.horizonY + 3.5))
            ctx.stroke(tick, with: .color(.white.opacity(highContrast ? 1 : 0.7)),
                       style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }
        .allowsHitTesting(false)
    }
}

/// Time above the sun while you hold it. Becomes a glass pill when it snaps to a marker.
struct SunLabel: View {
    let text: String
    let snapped: Bool
    let visible: Bool

    var body: some View {
        Text(snapped ? text.uppercased() : text)
            .font(.system(size: 9.5, weight: snapped ? .semibold : .medium, design: .monospaced))
            .tracking(snapped ? 0.5 : 0)
            .foregroundStyle(.white.opacity(snapped ? 1 : 0.8))
            .padding(.horizontal, snapped ? 8 : 0)
            .padding(.vertical, snapped ? 3 : 0)
            .background {
                if snapped { GlassCapsule().transition(.opacity) }
            }
            .fixedSize()
            .opacity(visible ? 1 : 0)
            .animation(Motion.pop, value: snapped)
            .animation(Motion.snappy, value: visible)
            .allowsHitTesting(false)
    }
}

/// The one body in the sky: a solid glowing sun by day, today's moon by night.
struct CelestialOrb: View {
    /// 0 = fully moon, 1 = fully sun; in between both are drawn, overlapping, so the orb never
    /// thins out.
    let rise: Double
    let palette: Palette
    let moonPhase: Double
    let grabbed: Bool
    let snapped: Bool

    var body: some View {
        let glow = palette.glowColor
        let sun = min(1, rise * 2), moon = min(1, (1 - rise) * 2)
        ZStack {
            MoonDisc(phase: moonPhase)
                .frame(width: 14, height: 14)
                .shadow(color: Color(hex: 0xDDE4FF).opacity(0.55), radius: grabbed ? 10 : 7)
                .opacity(moon)
            Circle()
                .fill(Color(hex: 0xFFF8E7))
                .frame(width: 13, height: 13)
                .shadow(color: .white.opacity(0.85), radius: 2.5)
                .shadow(color: glow.opacity(0.9), radius: grabbed ? 14 : 10)
                .shadow(color: glow.opacity(0.45), radius: grabbed ? 30 : 22)
                .opacity(sun)
        }
        .scaleEffect(snapped ? 1.22 : (grabbed ? 1.12 : 1))
        .animation(Motion.pop, value: snapped)
        .animation(Motion.snappy, value: grabbed)
        .allowsHitTesting(false)
    }
}

/// Hermite smoothstep: 0 below `a`, 1 above `b`, eased in between.
func smoothstep(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> Double {
    let t = min(1, max(0, (x - a) / (b - a)))
    return Double(t * t * (3 - 2 * t))
}

/// A moon drawn in its real phase (0 new, 0.5 full), lit from the right while waxing.
struct MoonDisc: View {
    let phase: Double

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: 0x2A2E44))
            MoonLitShape(phase: phase)
                .fill(RadialGradient(colors: [Color(hex: 0xFBFAF3), Color(hex: 0xC9CCD8)],
                                     center: .init(x: 0.42, y: 0.38), startRadius: 0, endRadius: 9))
            Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
        }
    }
}

struct MoonLitShape: Shape {
    var phase: Double

    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) / 2
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let k = cos(2 * .pi * phase)       // 1 new → -1 full
        let side: CGFloat = phase < 0.5 ? 1 : -1
        let n = 40
        var p = Path()
        // Bright limb, top to bottom.
        for i in 0...n {
            let a = -Double.pi / 2 + Double.pi * Double(i) / Double(n)
            let pt = CGPoint(x: c.x + side * r * CGFloat(cos(a)), y: c.y + r * CGFloat(sin(a)))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        // Terminator, bottom back to top.
        for i in 0...n {
            let a = Double.pi / 2 - Double.pi * Double(i) / Double(n)
            p.addLine(to: CGPoint(x: c.x + side * r * CGFloat(k * cos(a)), y: c.y + r * CGFloat(sin(a))))
        }
        p.closeSubpath()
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
                    Stars(amount: palette.stars)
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

    private struct Speck { let x: Double; let y: Double; let r: Double; let phase: Double; let speed: Double }

    private static let specks: [Speck] = {
        var rng = SeededRandom(seed: 0x9E3779B97F4A7C15)
        return (0..<44).map { _ in
            Speck(x: rng.next(), y: rng.next(), r: 0.45 + rng.next() * 0.9,
                  phase: rng.next() * .pi * 2, speed: 0.4 + rng.next() * 1.2)
        }
    }()

    var body: some View {
        if amount > 0.01 {
            TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                Canvas { ctx, size in
                    for s in Self.specks {
                        let twinkle = 0.6 + 0.4 * sin(t * s.speed + s.phase)
                        let rect = CGRect(x: s.x * size.width, y: 0.08 * size.height + s.y * size.height * 0.5,
                                          width: s.r * 2, height: s.r * 2)
                        ctx.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.75 * amount * twinkle)))
                    }
                }
            }
            .allowsHitTesting(false)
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
