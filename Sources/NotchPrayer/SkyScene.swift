import SwiftUI

/// Maps times of day onto a sun-path curve, centred on Dhuhr (solar noon).
struct SunPath {
    let size: CGSize
    let noon: Date
    let horizonY: CGFloat
    private let amp: CGFloat
    private let v0: Double

    static let day: TimeInterval = 86_400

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
        horizonY = size.height * 0.5
        v0 = cos(2 * .pi * schedule[.sunrise].timeIntervalSince(noon) / Self.day)
        let top: CGFloat = 18, bottom: CGFloat = 10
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

/// The sun path: horizon, dashed arc, one glowing sun that follows the cursor.
struct SkyScene: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var scrub: ScrubModel
    @Environment(\.colorSchemeContrast) private var contrast

    let schedule: DaySchedule
    let palette: Palette

    var body: some View {
        let t = scrub.time ?? store.now
        GeometryReader { geo in
            let path = SunPath(size: geo.size, schedule: schedule)
            let sun = path.point(t)
            let above = sun.y < path.horizonY
            let high = contrast == .increased

            ZStack(alignment: .topLeading) {
                PathLines(path: path, schedule: schedule, accent: palette.accentColor, highContrast: high)

                // Hijri date sits just under the horizon, like a caption for the day.
                Text(store.hijriLabel)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(high ? 0.9 : 0.62))
                    .position(x: geo.size.width / 2, y: path.horizonY + 13)

                // Hairline from the horizon down to a sun that has set.
                if !above {
                    Rectangle()
                        .fill(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.1)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 1, height: max(0, sun.y - path.horizonY))
                        .position(x: sun.x, y: (sun.y + path.horizonY) / 2)
                }

                SunLabel(text: label(t), snapped: scrub.snapped != nil, accent: palette.accentColor)
                    .position(x: min(max(sun.x, 44), geo.size.width - 44), y: max(10, sun.y - 20))

                SunOrb(above: above, palette: palette, scrubbing: scrub.isActive, snapped: scrub.snapped != nil)
                    .position(sun)
            }
            .onAppear { scrub.sceneFrame = geo.frame(in: .named("canvas")) }
            .onChange(of: geo.frame(in: .named("canvas"))) { _, f in scrub.sceneFrame = f }
        }
    }

    private func label(_ t: Date) -> String {
        if let m = scrub.snapped {
            let title = m == .lastThird ? "Last third" : m.title
            return "\(title) · \(store.timeString(t))"
        }
        return store.timeString(t)
    }
}

/// Horizon line, dashed arc, sunrise tick and the last-third-of-the-night band.
struct PathLines: View {
    let path: SunPath
    let schedule: DaySchedule
    let accent: Color
    let highContrast: Bool

    var body: some View {
        Canvas { ctx, size in
            let lineAlpha = highContrast ? 0.85 : 0.5
            var horizon = Path()
            horizon.move(to: CGPoint(x: 0, y: path.horizonY))
            horizon.addLine(to: CGPoint(x: size.width, y: path.horizonY))
            ctx.stroke(horizon, with: .color(.white.opacity(lineAlpha * 0.7)), lineWidth: 0.75)

            let dashed = StrokeStyle(lineWidth: highContrast ? 1.6 : 1.2, lineCap: .round, dash: [3, 4])
            let full = path.curve()
            ctx.drawLayer { above in
                above.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: path.horizonY)))
                above.stroke(full, with: .color(.white.opacity(lineAlpha + 0.15)), style: dashed)
            }
            ctx.drawLayer { below in
                below.clip(to: Path(CGRect(x: 0, y: path.horizonY, width: size.width, height: size.height)))
                below.stroke(full, with: .color(.white.opacity(lineAlpha * 0.6)), style: dashed)
            }

            // Last third of the night: a soft glowing band along the arc up to Fajr.
            if let lt = schedule.time(.lastThird) {
                let a = path.fraction(lt), b = path.fraction(schedule[.fajr])
                // The band may wrap past midnight at the edges of the path.
                let spans: [(Double, Double)] = a < b ? [(a, b)] : [(a, 1), (0, b)]
                do {
                    ctx.drawLayer { l in
                        l.addFilter(.shadow(color: accent.opacity(0.9), radius: 5))
                        for (s, e) in spans {
                            l.stroke(path.curve(from: s, to: e, steps: 40), with: .color(accent.opacity(0.85)),
                                     style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                        }
                    }
                    let start = path.point(fraction: a)
                    ctx.fill(Path(ellipseIn: CGRect(x: start.x - 2, y: start.y - 2, width: 4, height: 4)),
                             with: .color(accent))
                }
            }

            // Sunrise: a small upright tick on the horizon.
            let sr = path.point(schedule[.sunrise])
            var tick = Path()
            tick.move(to: CGPoint(x: sr.x, y: path.horizonY - 4))
            tick.addLine(to: CGPoint(x: sr.x, y: path.horizonY + 4))
            ctx.stroke(tick, with: .color(.white.opacity(highContrast ? 1 : 0.8)),
                       style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
        .allowsHitTesting(false)
    }
}

struct SunLabel: View {
    let text: String
    let snapped: Bool
    let accent: Color

    var body: some View {
        Text(snapped ? text.uppercased() : text)
            .font(.system(size: 9.5, weight: snapped ? .bold : .medium, design: .monospaced))
            .tracking(snapped ? 0.6 : 0)
            .foregroundStyle(.white.opacity(snapped ? 1 : 0.75))
            .padding(.horizontal, snapped ? 8 : 0)
            .padding(.vertical, snapped ? 3 : 0)
            .background {
                if snapped {
                    GlassCapsule(tint: accent)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .fixedSize()
            .animation(Motion.pop, value: snapped)
            .allowsHitTesting(false)
    }
}

/// The single sun. Glows by day, becomes a ring below the horizon, gets a prism halo while scrubbing.
struct SunOrb: View {
    let above: Bool
    let palette: Palette
    let scrubbing: Bool
    let snapped: Bool

    var body: some View {
        let glow = palette.glowColor
        ZStack {
            if scrubbing {
                Circle()
                    .strokeBorder(AngularGradient(colors: Prism.colors, center: .center), lineWidth: 2)
                    .frame(width: 26, height: 26)
                    .blur(radius: 1.2)
                    .opacity(0.8)
                    .rotationEffect(.degrees(snapped ? 180 : 0))
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
            if above {
                Circle()
                    .fill(RadialGradient(colors: [.white, glow], center: .center, startRadius: 1, endRadius: 8))
                    .frame(width: 13, height: 13)
                    .shadow(color: .white.opacity(0.9), radius: 3)
                    .shadow(color: glow, radius: 12)
                    .shadow(color: glow.opacity(0.6), radius: 26)
            } else {
                Circle()
                    .fill(Color.black.opacity(0.35))
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                    .frame(width: 12, height: 12)
                    .shadow(color: glow.opacity(0.8), radius: 8)
            }
        }
        .scaleEffect(snapped ? 1.3 : (scrubbing ? 1.12 : 1))
        .animation(Motion.pop, value: snapped)
        .animation(Motion.snappy, value: scrubbing)
        .allowsHitTesting(false)
    }
}

// MARK: - Background

/// Full-bleed sky for the open notch: black at the notch, then the time-of-day gradient,
/// stars or dust, and soft layered hills at the bottom.
struct SkyBackground: View {
    let palette: Palette
    let notchHeight: CGFloat
    let reduceTransparency: Bool

    var body: some View {
        GeometryReader { g in
            let start = min(0.45, (notchHeight * 0.9) / max(1, g.size.height))
            ZStack(alignment: .bottom) {
                LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: palette.top, location: start + 0.12),
                    .init(color: palette.bottom, location: 1),
                ], startPoint: .top, endPoint: .bottom)

                // Bloom of light rising from the horizon.
                RadialGradient(colors: [palette.glowColor.opacity(0.45), .clear],
                               center: .bottom, startRadius: 4, endRadius: g.size.width * 0.6)
                    .blendMode(.screen)

                if !reduceTransparency {
                    Atmosphere(palette: palette)
                }

                Hills(palette: palette)
                    .frame(height: 46)
                    .opacity(0.75)
            }
        }
    }
}

enum Prism {
    static let colors: [Color] = [
        Color(hex: 0xFF6A88), Color(hex: 0xFFB86B), Color(hex: 0xFFF27A), Color(hex: 0x7DFFB3),
        Color(hex: 0x6BD5FF), Color(hex: 0x9C7BFF), Color(hex: 0xFF6A88),
    ]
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

/// Soft drifting hill layers with atmospheric haze, far to near.
struct Hills: View {
    let palette: Palette

    private struct Layer { let rise: CGFloat; let amp: CGFloat; let f1: Double; let f2: Double; let seed: Double; let speed: Double }
    private let layers: [Layer] = [
        Layer(rise: 0.75, amp: 7, f1: 0.016, f2: 0.043, seed: 1.3, speed: 0.015),
        Layer(rise: 0.58, amp: 7, f1: 0.022, f2: 0.051, seed: 4.1, speed: 0.03),
        Layer(rise: 0.4, amp: 6, f1: 0.029, f2: 0.067, seed: 7.7, speed: 0.05),
        Layer(rise: 0.22, amp: 5, f1: 0.036, f2: 0.081, seed: 2.9, speed: 0.08),
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                for (i, l) in layers.enumerated() {
                    let base = size.height * (1 - l.rise)
                    let phase = t * l.speed
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: size.height))
                    var x: CGFloat = 0
                    while x <= size.width + 4 {
                        let xd = Double(x)
                        let y = base - l.amp * CGFloat(0.6 * sin(xd * l.f1 + l.seed + phase)
                                                       + 0.4 * sin(xd * l.f2 + l.seed * 2 + phase * 1.6))
                        p.addLine(to: CGPoint(x: x, y: y))
                        x += 4
                    }
                    p.addLine(to: CGPoint(x: size.width, y: size.height))
                    p.closeSubpath()
                    let c = palette.hills[min(i, palette.hills.count - 1)]
                    // Far layers fade into haze, near layers are solid: depth without detail.
                    let hazeAmount = 0.55 - Double(i) * 0.17
                    let top = c.mix(palette.haze, max(0, hazeAmount)).color
                    ctx.fill(p, with: .linearGradient(Gradient(colors: [top, c.color]),
                                                       startPoint: CGPoint(x: 0, y: base - l.amp),
                                                       endPoint: CGPoint(x: 0, y: size.height)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Twinkling stars at night and slow floating dust in daylight.
struct Atmosphere: View {
    let palette: Palette

    private struct Speck { let x: Double; let y: Double; let r: Double; let phase: Double; let speed: Double }

    private static let specks: [Speck] = {
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func rnd() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        return (0..<50).map { _ in
            Speck(x: rnd(), y: rnd(), r: 0.5 + rnd() * 1.1, phase: rnd() * .pi * 2, speed: 0.6 + rnd() * 1.8)
        }
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                if palette.stars > 0.01 {
                    for s in Self.specks {
                        let twinkle = 0.55 + 0.45 * sin(t * s.speed + s.phase)
                        let rect = CGRect(x: s.x * size.width, y: 0.12 * size.height + s.y * size.height * 0.6,
                                          width: s.r * 2, height: s.r * 2)
                        ctx.fill(Path(ellipseIn: rect), with: .color(.white.opacity(palette.stars * twinkle)))
                    }
                }
                if palette.dust > 0.01 {
                    let glow = palette.glowColor
                    for s in Self.specks.prefix(20) {
                        let y = (s.y - t * 0.012 * s.speed).truncatingRemainder(dividingBy: 1)
                        let yy = (y < 0 ? y + 1 : y) * size.height
                        let x = s.x * size.width + 6 * sin(t * 0.5 + s.phase)
                        let a = palette.dust * (0.4 + 0.6 * sin(t * 0.8 + s.phase).magnitude)
                        let rect = CGRect(x: x, y: yy, width: s.r * 1.6, height: s.r * 1.6)
                        ctx.fill(Path(ellipseIn: rect), with: .color(glow.opacity(a)))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}
